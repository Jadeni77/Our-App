"""Reads a .glb into plain arrays: every mesh in world space, y up, with its texture coordinates, and the pictures.

It knows as much of the format as the two files of the deer use. Nothing in a file is run: its bytes are read as
numbers and as pictures, and that is all.
"""
import io
import json
import struct
from typing import NamedTuple

import numpy as np
from PIL import Image

KINDS = {5125: np.uint32, 5126: np.float32}
WIDTHS = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}


class Mesh(NamedTuple):
    name: str
    points: np.ndarray
    normals: np.ndarray
    faces: np.ndarray
    uv: np.ndarray


class File:
    def __init__(self, path):
        with open(path, "rb") as file:
            self.raw = file.read()
        length = struct.unpack("<I", self.raw[12:16])[0]
        self.head = json.loads(self.raw[20:20 + length])
        # The numbers and the pictures follow the header, behind eight bytes of their own.
        self.start = 20 + length + 8

    def meshes(self):
        """Every mesh, where the nodes it hangs on put it."""
        found = []

        def visit(index, above):
            node = self.head["nodes"][index]
            if any(key in node for key in ("translation", "rotation", "scale")):
                raise ValueError("only nodes that are placed by a matrix can be read")
            place = above @ np.array(node.get("matrix", np.eye(4)), float).reshape(4, 4).T
            if "mesh" in node:
                mesh = self.head["meshes"][node["mesh"]]
                name = node.get("name") or mesh["name"]
                found.extend(self._placed(name, primitive, place) for primitive in mesh["primitives"])
            for child in node.get("children", []):
                visit(child, place)

        for root in self.head["scenes"][self.head.get("scene", 0)]["nodes"]:
            visit(root, np.eye(4))
        return found

    def pictures(self, kind="RGB"):
        found = []
        for image in self.head["images"]:
            view = self.head["bufferViews"][image["bufferView"]]
            at = self.start + view.get("byteOffset", 0)
            found.append(Image.open(io.BytesIO(self.raw[at:at + view["byteLength"]])).convert(kind))
        return found

    def _placed(self, name, primitive, place):
        lists = primitive["attributes"]
        turn, move = place[:3, :3], place[:3, 3]
        points = self._list(lists["POSITION"]).astype(float) @ turn.T + move
        normals = self._list(lists["NORMAL"]).astype(float) @ np.linalg.inv(turn)
        normals /= np.linalg.norm(normals, axis=1, keepdims=True).clip(1e-9)
        faces = self._list(primitive["indices"]).reshape(-1, 3).astype(int)
        if np.linalg.det(turn) < 0:
            faces = faces[:, ::-1]
        return Mesh(name, points, normals, faces, self._list(lists["TEXCOORD_0"]).astype(float))

    def _list(self, index):
        """One of the file's lists of numbers, a row for each entry."""
        entry = self.head["accessors"][index]
        view = self.head["bufferViews"][entry["bufferView"]]
        kind, width, count = KINDS[entry["componentType"]], WIDTHS[entry["type"]], entry["count"]
        if view.get("byteStride", 0) not in (0, np.dtype(kind).itemsize * width):
            raise ValueError("lists that are mixed with others cannot be read")
        at = self.start + view.get("byteOffset", 0) + entry.get("byteOffset", 0)
        return np.frombuffer(self.raw, kind, count * width, at).reshape(count, width)
