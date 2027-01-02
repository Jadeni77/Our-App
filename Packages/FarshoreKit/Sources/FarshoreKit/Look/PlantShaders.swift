import Foundation

/// The Metal for everything that grows, and for the wood and stone among it.
extension Shaders {
    /// windClock: seconds, strength, and which way it blows (x, z).
    /// plantReach: fades out between x and y metres; z is 1 for a mesh of many
    /// plants, whose own node says nothing about where each one stands.
    /// plantEye: where the player's camera is. Asked for by name because
    /// SceneKit's own answer, while it draws shadows, is where the *sun* is.
    /// plantFocus: the player's chest. What stands between the two thins out.
    private static let plantArguments = """
    float4 windClock;
    float4 plantReach;
    float4 plantEye;
    float4 plantFocus;
    """

    /// Gusts cross the island as one long wave, so a hillside leans in turn and
    /// not all at once; the shiver on top is each leaf's own.
    private static let wind = """
    static float3 fsWind(float3 at, float3 root, float sway, float4 clock) {
        float t = clock.x;
        float along = dot(root.xz, clock.zw);
        float gust = 0.55 + 0.45 * sin(along * 0.055 - t * 0.85) * sin(along * 0.021 - t * 0.33 + 1.7);
        float lean = sway * sway * gust * 0.40 * clock.y;
        float3 shake = sin(float3(2.9, 2.3, 3.4) * t + at.yzx * float3(1.9, 1.3, 1.6) + root.x) * (0.040 * sway * clock.y * (0.4 + gust));
        return float3(clock.z * lean, -lean * 0.10, clock.w * lean) + shake;
    }
    """

    /// What is thrown for a place, to a tenth of whatever places are counted in: from 0 up to
    /// but not quite 1, and the same on every graphics chip. So it is whole numbers that are
    /// multiplied here. The last digits of a sine are quicker to write, and each kind of chip
    /// has its own: every phone would have another meadow, and none of them the one that was
    /// looked at while it was made.
    static let dice = """
    static float fsRoll(float2 p) {
        uint2 at = uint2(int2(rint(p * 10.0)));
        uint n = at.x * 374761393u + at.y * 668265263u;
        n = (n ^ (n >> 13)) * 1274126177u;
        return float((n ^ (n >> 16)) >> 8) / 16777216.0;
    }
    """

    /// The same, for what is worked out here.
    static func roll(_ p: SIMD2<Float>) -> Float {
        func whole(_ x: Float) -> UInt32 { UInt32(bitPattern: Int32((x * 10).rounded(.toNearestOrEven))) }
        var n = whole(p.x) &* 374_761_393 &+ whole(p.y) &* 668_265_263
        n = (n ^ (n >> 13)) &* 1_274_126_177
        return Float((n ^ (n >> 16)) >> 8) / 16_777_216
    }

    /// The shade of whatever has grown there: `plantShape` gives it that one.
    static func tint(ofRoot root: SIMD3<Float>) -> Float { roll((SIMD2(root.x, root.z) * 7).rounded(.down)) }

    /// fsUV: texture coordinates and sheet. fsLook: shade, tint, how much of it
    /// is still there, height above the root. fsOut: normal, in the world.
    /// fsFrom: where it is from the camera, and whether it parts at all. fsLine:
    /// the way from the camera to the player.
    static let plantVaryings = """
    float3 fsUV;
    float4 fsLook;
    float3 fsOut;
    float4 fsFrom;
    float3 fsLine;
    """

    /// Leaves part for the camera rather than filling the picture. Asked of
    /// every pixel and not of the corners: some of these cards are longer than
    /// the gap is wide, and two corners outside it say nothing about the middle.
    private static let parting = """
    static float fsParted(float4 from, float3 line) {
        float along = saturate(dot(from.xyz, line) / max(dot(line, line), 0.001));
        float off = distance(from.xyz, line * along);
        float room = smoothstep(0.7, 2.1, length(from.xyz)) * mix(1.0, smoothstep(0.25, 1.25, off), step(along, 0.93));
        return mix(1.0, room, from.w);
    }
    """

    static let plantShape = plant()

    /// What runs along the ground. Whoever walks through it has the leaves give way before their legs.
    static let vineShape = plant(loose: """
    float2 fsOff = fsAt.xz - plantFocus.xz;
    float fsPush = smoothstep(0.42, 0.10, length(fsOff)) * smoothstep(0.02, 0.10, fsPack.y);
    fsAt.xz += fsOff / max(length(fsOff), 0.05) * (fsPush * 0.14);
    fsAt.y -= fsPush * 0.07;
    """)

    /// For a tree on its way down, which is not where its node is any more: its shade, and how the wind
    /// takes it, go by where it stood.
    ///
    /// plantRoot: where that was, and 1 and how much of it is gone. Its branches sink into the grass and thin out,
    /// and its leaves come off, one twig after the other: each corner knows the middle of the twig that it
    /// is part of, and when that comes off, 0 to 1.
    ///
    /// plantFloor: the ground that it has come down on. The way up from there is one long: here are x and z of
    /// it, and how far along it the ground is. Then how far down to there everything has gone, 0 to 1.
    static let fallingWood = plant(arguments: falling, workings: loosening, root: "plantRoot.xyz", loose: """
    fsAt = fsDown(fsAt, plantFloor);
    fsAt.y -= pow(max(plantRoot.w - 1.0, 0.0), 2.0) * 0.6;
    """, left: "saturate((2.0 - plantRoot.w) * 1.8)")
    static let fallingLeaves = plant(arguments: falling, workings: loosening, root: "plantRoot.xyz", loose: """
    fsAt = fsTwig(fsAt, (scn_node.modelTransform * float4(_geometry.texcoords[2], _geometry.texcoords[3].x, 1.0)).xyz, _geometry.texcoords[3].y, plantRoot.w - 1.0, plantFloor);
    """)
    private static let falling = """
    float4 plantRoot;
    float4 plantFloor;
    """

    static let loosening = """
    static float3 fsLoose(float3 at, float3 knot, float when, float gone) {
        float off = saturate((gone - 0.7 * when) / 0.3);
        return knot + (at - knot) * (1.0 - off * off) - float3(0.0, off * off * 1.4, 0.0);
    }
    static float3 fsDown(float3 at, float4 ground) {
        float3 up = float3(ground.x, sqrt(max(1.0 - dot(ground.xy, ground.xy), 0.0)), ground.y);
        return at - up * (max(dot(up, at) - ground.z, 0.0) * ground.w);
    }
    // All of it as far as the middle: its leaves are not pressed flat.
    static float3 fsTwig(float3 at, float3 knot, float when, float gone, float4 ground) {
        return fsLoose(at, knot, when, gone) + (fsDown(knot, ground) - knot);
    }
    """

    /// - Parameters:
    ///   - root: where it grows, and that is where its node is as long as it stands. Its shade goes by that, and how the wind takes it, and how far off it is.
    ///   - loose: what happens to it before there is any wind. `fsAt` is where it is.
    ///   - left: how much of it there is.
    private static func plant(arguments: String = "", workings: String = "", root: String = "scn_node.modelTransform[3].xyz", loose: String = "", left: String = "1.0") -> String { """
    #pragma arguments
    \(plantArguments)
    \(arguments)
    #pragma varyings
    \(plantVaryings)
    #pragma declaration
    \(dice)
    \(wind)
    \(workings)
    #pragma body
    float2 fsPack = _geometry.texcoords[1];
    float fsSheet = floor(fsPack.x * 0.5);
    float3 fsAt = (scn_node.modelTransform * float4(_geometry.position.xyz, 1.0)).xyz;
    float3 fsRoot = plantReach.z > 0.5 ? fsAt : \(root);
    float3 fsEye = plantEye.xyz;
    float fsAway = distance(fsRoot, fsEye);
    out.fsUV = float3(_geometry.texcoords[0], fsSheet);
    out.fsLook = float4(fsPack.x - 2.0 * fsSheet, fsRoll(floor(fsRoot.xz * (plantReach.z > 0.5 ? 0.7 : 7.0))),
                        smoothstep(plantReach.y, plantReach.x, fsAway) * \(left), fsPack.y);
    out.fsOut = normalize((scn_node.modelTransform * float4(_geometry.normal, 0.0)).xyz);
    \(loose)
    fsAt += fsWind(fsAt, fsRoot, fsPack.y, windClock);
    out.fsFrom = float4(fsAt - fsEye, 1.0 - step(0.5, plantReach.w));
    out.fsLine = plantFocus.xyz - fsEye;
    _geometry.position.xyz = (scn_node.inverseModelTransform * float4(fsAt, 1.0)).xyz;
    """
    }

    /// Seen from far enough away a tree is a picture of a tree. It turns to
    /// face the camera, and shows the side of the tree the camera would see.
    static let farShape = """
    #pragma arguments
    \(plantArguments)
    #pragma varyings
    \(plantVaryings)
    #pragma declaration
    \(dice)
    #pragma body
    float3 fsBase = _geometry.position.xyz;
    float3 fsEye = plantEye.xyz;
    float2 fsTo = fsEye.xz - fsBase.xz;
    float fsAway = length(fsTo);
    fsTo /= max(fsAway, 0.001);
    float2 fsCorner = _geometry.texcoords[0];
    float2 fsPack = _geometry.texcoords[1];
    float2 fsFoot = _geometry.texcoords[2];
    // Measured as `Greenery` measures it, up hill and down: whatever is too far
    // off to be lent a model has to have its picture.
    fsAway = distance(float3(fsFoot.x, fsBase.y, fsFoot.y), fsEye);
    float fsSheet = floor(fsPack.x);
    float fsYaw = (fsPack.x - fsSheet) * 6.2831853;
    float fsSide = fmod(floor((atan2(fsTo.x, fsTo.y) - fsYaw) / 0.78539816 + 0.5) + 32.0, 8.0);
    out.fsUV = float3((fmod(fsSide, 4.0) + fsCorner.x + 0.5) * 0.25, (floor(fsSide * 0.25) + 1.0 - fsCorner.y) * 0.5, fsSheet);
    float3 fsRight = float3(fsTo.y, 0.0, -fsTo.x);
    out.fsLook = float4(0.92, fsRoll(floor(fsFoot * 7.0)), smoothstep(plantReach.x, plantReach.y, fsAway), 0.0);
    out.fsOut = normalize(fsRight * fsCorner.x * 1.7 + float3(0.0, (fsCorner.y - 0.55) * 1.5 + 0.35, 0.0) + float3(fsTo.x, 0.0, fsTo.y) * 0.55);
    out.fsFrom = float4(0.0);
    out.fsLine = float3(0.0);
    float fsHere = step(plantReach.x, fsAway);
    _geometry.position.xyz = fsBase + (fsRight * (fsCorner.x * _geometry.normal.x) + float3(0.0, fsCorner.y * _geometry.normal.y, 0.0)) * fsHere;
    """

    /// Cut out by the leaf's own outline. The threshold falls as the picture
    /// shrinks, or a tree would go bald as it walks away.
    static let leaves = leaves(thinned: "smoothstep(0.06, 0.30, abs(dot(normalize(cross(dfdx(_surface.position), dfdy(_surface.position))), normalize(_surface.position))))")
    /// The same for a plant that lies on the ground. There is nothing behind such a leaf but that.
    static let wholeLeaves = leaves(thinned: "1.0")
    /// - Parameter thinned: how much of one is there, 0 to 1. A card seen edge-on is a smear of leaves, and in a tree there are plenty behind it.
    private static func leaves(thinned: String) -> String { """
    #pragma arguments
    texture2d_array<float> leafSheets;
    float4 leafSky;
    #pragma declaration
    \(parting)
    #pragma body
    constexpr sampler fsLeaf(filter::linear, mip_filter::linear, address::repeat);
    uint fsWhich = uint(in.fsUV.z + 0.5);
    float4 fsC = leafSheets.sample(fsLeaf, in.fsUV.xy, fsWhich);
    float2 fsPx = dfdx(in.fsUV.xy) * leafSheets.get_width(), fsPy = dfdy(in.fsUV.xy) * leafSheets.get_height();
    float fsLod = max(0.5 * log2(max(dot(fsPx, fsPx), dot(fsPy, fsPy)) + 1e-8), 0.0);
    float fsGrain = fract(52.9829189 * fract(dot(floor(in.fragmentPosition.xy), float2(0.06711056, 0.00583715))));
    float fsShown = in.fsLook.z * fsParted(in.fsFrom, in.fsLine) * \(thinned);
    if (fsC.a < mix(0.44, 0.17, saturate(fsLod * 0.25)) || fsGrain > fsShown) { discard_fragment(); }
    float3 fsTint = mix(float3(0.66, 0.83, 0.64), float3(1.03, 0.95, 0.72), in.fsLook.y);
    float3 fsColor = fsC.rgb * fsTint * mix(0.22, 1.12, in.fsLook.x);
    _surface.diffuse = float4(fsColor, 1.0);
    _surface.normal = normalize((scn_frame.viewTransform * float4(in.fsOut, 0.0)).xyz);
    _surface.emission = float4(fsColor * leafSky.rgb * (0.60 + 0.40 * in.fsOut.y), 1.0);
    """ }

    /// A leaf is lit from in front, and glows when the light is behind it.
    static let leafLight = """
    float fsFacing = dot(_surface.normal, _light.direction);
    float fsFront = saturate(fsFacing * 0.74 + 0.26);
    float fsBehind = saturate(-fsFacing) * 0.30 + 0.55 * pow(saturate(dot(-_surface.view, _light.direction)), 4.0);
    _lightingContribution.diffuse += _light.intensity.rgb * (fsFront * 0.92 + fsBehind * float3(0.95, 1.0, 0.42));
    """

    // MARK: - Wood and stone

    /// solidLook: x moss on top, y how far toward the island's own grey, or away from it if it
    /// is less than nothing, z sea level (for the tide line), w how much paler than its
    /// picture: 1 is twice as light.
    static let solidArguments = """
    texture2d_array<float> solidColors;
    texture2d_array<float> solidShapes;
    float4 solidLook;
    """

    static let solidBody = """
    constexpr sampler fsHard(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));
    uint fsWhich = uint(in.fsUV.z + 0.5);
    float2 fsAtUV = in.fsUV.xy;
    float fsGrain = fract(52.9829189 * fract(dot(floor(in.fragmentPosition.xy), float2(0.06711056, 0.00583715))));
    if (fsGrain > in.fsLook.z * fsParted(in.fsFrom, in.fsLine)) { discard_fragment(); }
    float3 fsC = solidColors.sample(fsHard, fsAtUV, fsWhich).rgb;
    float3 fsK = solidShapes.sample(fsHard, fsAtUV, fsWhich).rgb;
    float3 fsN = fsRelief(normalize(_surface.normal), _surface.position, fsAtUV, fsK.rg * 2.0 - 1.0);
    _surface.normal = fsN;
    float3 fsUp = normalize((scn_frame.inverseViewTransform * float4(fsN, 0.0)).xyz);
    float3 fsWhere = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
    float fsGrey = dot(fsC, float3(0.30, 0.55, 0.15));
    // Wood that was cut just now is not grey yet, and has no moss on it.
    float fsFresh = step(\(Float(Timber.pale) - 0.5), in.fsUV.z);
    fsC = mix(fsC, fsGrey * float3(1.02, 0.96, 0.88), mix(solidLook.y, min(solidLook.y, -0.2), fsFresh)) * (1.0 + solidLook.w);
    float fsMoss = smoothstep(0.35, 0.80, fsUp.y + fsGrey * 0.5) * solidLook.x * (1.0 - fsFresh) * smoothstep(1.5, 5.0, fsWhere.y - solidLook.z);
    fsC = mix(fsC, fsGrey * float3(0.62, 0.78, 0.30), fsMoss);
    float fsWet = smoothstep(0.85, 0.25, fsWhere.y - solidLook.z);
    fsC *= mix(1.0, 0.46, fsWet) * (0.86 + 0.28 * in.fsLook.y) * (0.45 + 0.55 * in.fsLook.x);
    _surface.diffuse = float4(fsC, 1.0);
    _surface.roughness = mix(clamp(fsK.b, 0.35, 1.0), 0.22, fsWet * 0.8);
    _surface.metalness = 0.0;
    """

    /// What `solidBody` calls.
    static let solidWorkings = relief + "\n" + parting

    static let solid = """
    #pragma arguments
    \(solidArguments)
    #pragma declaration
    \(solidWorkings)
    #pragma body
    \(solidBody)
    """

    /// Wood on somebody's back, and between them and the sun its edges are lit as theirs are.
    static let carried = """
    #pragma arguments
    \(solidArguments)
    float4 personSun;
    #pragma declaration
    \(solidWorkings)
    \(fold)
    #pragma body
    \(solidBody)
    float3 fsSun = (scn_frame.viewTransform * float4(personSun.xyz, 0.0)).xyz;
    _surface.normal = normalize(mix(_surface.normal, _surface.view, fsHem(_surface.normal, _surface.view, fsSun, scn_frame.viewTransform[1].xyz)));
    """

    /// A float: light wood at the one end of `fsLook.y`, and a white feather at the other. coatSun: as in `coat`.
    static let float = """
    #pragma arguments
    texture2d<float> roastNoise;
    float4 personSun;
    float4 coatSun;
    #pragma declaration
    \(fold)
    #pragma body
    constexpr sampler fsHard(filter::linear, mip_filter::linear, address::repeat);
    float fsFine = roastNoise.sample(fsHard, in.fsUV.xy * float2(6.0, 0.8)).r;
    float3 fsC = mix(float3(0.50, 0.33, 0.17) * (0.72 + 0.5 * fsFine), float3(0.84, 0.85, 0.84), in.fsLook.y) * in.fsLook.x;
    _surface.diffuse = float4(fsC, 1.0);
    _surface.roughness = 0.55;
    _surface.metalness = 0.0;
    float3 fsSun = (scn_frame.viewTransform * float4(personSun.xyz, 0.0)).xyz;
    _surface.normal = normalize(mix(_surface.normal, _surface.view, fsHem(_surface.normal, _surface.view, fsSun, scn_frame.viewTransform[1].xyz)));
    // A feather is as thin as paper, and the light comes through it. With its back to the sun it would be as grey as the sea behind it. (The stone on the hook is darker than that.)
    float3 fsFrom = (scn_frame.viewTransform * float4(coatSun.xyz, 0.0)).xyz;
    _surface.normal = normalize(mix(_surface.normal, fsFrom, 0.75 * in.fsLook.y * smoothstep(0.4, 0.8, in.fsLook.x)));
    """

    /// A piece of meat, dark red with a little fat in it, and over a fire brown, and black where it sticks out. What a bite has left is lighter.
    ///
    /// roastLook: x how brown it is, 0 to 1.
    static let roast = """
    #pragma arguments
    texture2d<float> roastNoise;
    float4 roastLook;
    float4 personSun;
    #pragma declaration
    \(fold)
    #pragma body
    constexpr sampler fsHard(filter::linear, mip_filter::linear, address::repeat);
    float3 fsBroad = roastNoise.sample(fsHard, in.fsUV.xy * float2(1.0, 0.55)).rgb, fsFine = roastNoise.sample(fsHard, in.fsUV.xy * float2(2.0, 1.1) + 0.31).rgb;
    float fsFat = smoothstep(0.80, 0.97, fsBroad.b) * 0.55;
    float3 fsRaw = mix(mix(float3(0.120, 0.016, 0.015), float3(0.225, 0.040, 0.034), fsFine.g), float3(0.46, 0.31, 0.24), fsFat);
    float fsHere = smoothstep(0.0, 0.42, roastLook.x * 1.30 - fsBroad.r * 0.55 - fsFine.g * 0.30);
    float fsBlack = smoothstep(0.62, 0.95, fsFine.r * 0.55 + fsBroad.g * 0.35 + roastLook.x * 0.25) * smoothstep(0.6, 1.0, roastLook.x);
    float3 fsDone = mix(mix(float3(0.150, 0.052, 0.018), float3(0.300, 0.130, 0.045), fsFine.g), float3(0.022, 0.011, 0.007), fsBlack);
    float3 fsC = mix(mix(fsRaw, fsDone, fsHere), mix(float3(0.40, 0.17, 0.11), float3(0.52, 0.27, 0.18), fsBroad.b), in.fsLook.y);
    _surface.diffuse = float4(fsC * in.fsLook.x, 1.0);
    _surface.roughness = mix(0.30, mix(0.38, 0.62, fsBlack), fsHere) + 0.12 * fsBroad.r;
    _surface.metalness = 0.0;
    float3 fsSun = (scn_frame.viewTransform * float4(personSun.xyz, 0.0)).xyz;
    _surface.normal = normalize(mix(_surface.normal, _surface.view, fsHem(_surface.normal, _surface.view, fsSun, scn_frame.viewTransform[1].xyz)));
    """

    /// A root, and what a fire makes of it: its skin gets darker, and black where the flames were at it. Inside it is yellow.
    ///
    /// fsLook: x how light it is, y how far inside that is, 0 to 1.
    /// roastLook: x how done it is, 0 to 1.
    static let baked = """
    #pragma arguments
    texture2d<float> bakedColors;
    texture2d<float> bakedShapes;
    texture2d<float> roastNoise;
    float4 roastLook;
    float4 personSun;
    #pragma declaration
    \(relief)
    \(fold)
    #pragma body
    constexpr sampler fsHard(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));
    float3 fsSkin = bakedColors.sample(fsHard, in.fsUV.xy).rgb, fsK = bakedShapes.sample(fsHard, in.fsUV.xy).rgb;
    float3 fsBroad = roastNoise.sample(fsHard, in.fsUV.xy * 1.7).rgb, fsFine = roastNoise.sample(fsHard, in.fsUV.xy * 4.3 + 0.31).rgb;
    float fsDone = smoothstep(0.0, 0.5, roastLook.x * 1.3 - fsBroad.g * 0.5);
    float fsBlack = smoothstep(0.52, 0.80, fsBroad.r * 0.55 + fsFine.g * 0.30 + roastLook.x * 0.25) * smoothstep(0.35, 1.0, roastLook.x);
    float3 fsC = mix(mix(fsSkin, fsSkin * float3(0.46, 0.33, 0.27), fsDone), float3(0.016, 0.012, 0.010), fsBlack * 0.9);
    fsC = mix(fsC, mix(float3(0.46, 0.16, 0.022), float3(0.68, 0.31, 0.060), fsFine.b), in.fsLook.y);
    _surface.diffuse = float4(fsC * in.fsLook.x, 1.0);
    _surface.roughness = mix(clamp(fsK.b, 0.40, 1.0), 0.42, in.fsLook.y);
    _surface.metalness = 0.0;
    _surface.normal = fsRelief(normalize(_surface.normal), _surface.position, in.fsUV.xy, (fsK.rg * 2.0 - 1.0) * (1.0 - in.fsLook.y));
    float3 fsSun = (scn_frame.viewTransform * float4(personSun.xyz, 0.0)).xyz;
    _surface.normal = normalize(mix(_surface.normal, _surface.view, fsHem(_surface.normal, _surface.view, fsSun, scn_frame.viewTransform[1].xyz)));
    """

    /// For what a fire is made of. How light it is goes by where it is in the fire, and not by where
    /// that is: a stone in somebody's hand is the same stone.
    static let fireShape = solidShape(tint: "fsRoll(floor(_geometry.position.xz * 1.3))", heat: "fsPack.y")

    /// For wood that is carried about. Each stick has a shade of its own and keeps it: by where
    /// it is, as with a tree, it would change at every other step.
    static let carriedShape = solidShape(tint: "fsPack.y", heat: "0.0")
    /// The same for a rod, which bends, and the more the nearer to its tip: see `Rod.bent`.
    ///
    /// rodBend: how far its tip is from where it would be.
    static let rodShape = solidShape(tint: "fsPack.y", heat: "0.0", arguments: "float4 rodBend;", before: """
    float fsUp = saturate((_geometry.position.y - \(Rod.stiff)) / \(Rod.long - Rod.stiff));
    _geometry.position.xyz += rodBend.xyz * pow(fsUp, \(Rod.limber));
    _geometry.position.y -= \(Rod.less) * dot(rodBend.xyz, rodBend.xyz) * pow(fsUp, \(2 * Rod.limber - 1));
    """)

    /// For a stump, and for logs. They have the shade of the tree that they were part of, and thin out
    /// in the distance as it did.
    static let timberShape = """
    #pragma arguments
    \(plantArguments)
    #pragma varyings
    \(plantVaryings)
    #pragma body
    float2 fsPack = _geometry.texcoords[1];
    float fsSheet = floor(fsPack.x * 0.5);
    float3 fsEye = plantEye.xyz;
    out.fsUV = float3(_geometry.texcoords[0], fsSheet);
    out.fsLook = float4(fsPack.x - 2.0 * fsSheet, fsPack.y, smoothstep(plantReach.y, plantReach.x, distance(scn_node.modelTransform[3].xyz, fsEye)), 0.0);
    out.fsOut = normalize((scn_node.modelTransform * float4(_geometry.normal, 0.0)).xyz);
    out.fsFrom = float4((scn_node.modelTransform * float4(_geometry.position.xyz, 1.0)).xyz - fsEye, 1.0 - step(0.5, plantReach.w));
    out.fsLine = plantFocus.xyz - fsEye;
    """

    private static func solidShape(tint: String, heat: String, arguments: String = "", before: String = "") -> String { """
    #pragma arguments
    \(arguments)
    #pragma varyings
    \(plantVaryings)
    #pragma declaration
    \(dice)
    #pragma body
    \(before)
    float2 fsPack = _geometry.texcoords[1];
    float fsSheet = floor(fsPack.x * 0.5);
    float3 fsAt = (scn_node.modelTransform * float4(_geometry.position.xyz, 1.0)).xyz;
    out.fsUV = float3(_geometry.texcoords[0], fsSheet);
    out.fsLook = float4(fsPack.x - 2.0 * fsSheet, \(tint), 1.0, \(heat));
    out.fsOut = normalize((scn_node.modelTransform * float4(_geometry.normal, 0.0)).xyz);
    out.fsFrom = float4(0.0);
    out.fsLine = float3(0.0);
    """
    }

    /// Fruit, hung among the leaves and moving with them.
    static let berries = """
    #pragma declaration
    \(parting)
    #pragma body
    float fsGrain = fract(52.9829189 * fract(dot(floor(in.fragmentPosition.xy), float2(0.06711056, 0.00583715))));
    if (fsGrain > in.fsLook.z * fsParted(in.fsFrom, in.fsLine)) { discard_fragment(); }
    _surface.diffuse = float4(mix(float3(0.50, 0.012, 0.018), float3(0.66, 0.055, 0.020), in.fsLook.x), 1.0);
    _surface.roughness = 0.24;
    _surface.metalness = 0.0;
    """

    // MARK: - Grass

    /// Asks the ground what would grow at a spot. The same questions, in the
    /// same words, that `ground` asks before it paints — so grass stands where
    /// grass is painted.
    ///
    /// meadow: x metres between plants, y how far they reach, z how tall, w where
    /// they start. meadowIsle: x extent, y height scale, z sea level. meadowBare: up
    /// to four places nothing grows in, where (x, y) and how far round (z): water,
    /// and fires. meadowLawns: up to four places where hares live and keep what grows short,
    /// as in meadowBare. meadowFloors: what else nothing grows on, see `Floor`. plantReach says
    /// something else here than it does for a tree: where the player is standing (x, y), and
    /// how far over the ground the camera is (z). meadowDug: see `BareGround`.
    private static let meadowArguments = """
    \(plantArguments)
    float4 meadow;
    float4 meadowIsle;
    float4x4 meadowBare;
    float4x4 meadowLawns;
    float4x4 meadowFloors;
    texture2d<float> meadowGround;
    texture2d<float> meadowCover;
    texture2d<float> meadowNoise;
    texture2d<float> meadowDug;
    """

    private static let meadowGrowth = """
    \(dice)
    \(wind)
    \(Shaders.heights)
    \(Shaders.floors)
    constexpr sampler fsEdge(filter::linear, address::clamp_to_edge);
    constexpr sampler fsOver(filter::linear, address::repeat);
    struct FsSpot { float y; float3 up; float sand; float wood; float thick; float broad; float lush; float fray; };
    static FsSpot fsGrows(float2 spot, float4 isle, texture2d<float> ground, texture2d<float> cover, texture2d<float> noise) {
        FsSpot s;
        s.y = fsHeight(ground, spot, isle.x, isle.y);
        // To both sides, like the ground's own: by one side alone, one edge of every cliff is
        // steep a metre too soon and the other not at all.
        float2 east = float2(1.0, 0.0), south = east.yx;
        s.up = normalize(float3(fsHeight(ground, spot - east, isle.x, isle.y) - fsHeight(ground, spot + east, isle.x, isle.y), 2.0,
                                fsHeight(ground, spot - south, isle.x, isle.y) - fsHeight(ground, spot + south, isle.x, isle.y)));
        float3 kind = cover.sample(fsEdge, spot / isle.x, level(0)).rgb;
        float3 broad = noise.sample(fsOver, spot * 0.0113, level(0)).rgb;
        float3 mid = noise.sample(fsOver, spot * 0.071, level(0)).rgb;
        float above = s.y - isle.z;
        s.sand = smoothstep(\(GroundCover.sand.none), \(GroundCover.sand.all), above + (mid.r - 0.5) * 1.5 + (broad.r - 0.5) * 1.2);
        // It gives out a little before the rock comes through.
        float rock = smoothstep(0.17, 0.28, 1.0 - s.up.y + (mid.g - 0.5) * 0.16 + (kind.g - 0.5) * \(GroundCover.bare));
        s.wood = smoothstep(\(GroundCover.wood.none), \(GroundCover.wood.all), kind.r + (mid.r - 0.5) * 0.55);
        s.thick = (1.0 - s.sand) * (1.0 - rock) * (1.0 - s.wood * 0.72) * (0.55 + 0.75 * mid.g);
        s.thick = max(s.thick, s.sand * (1.0 - rock) * smoothstep(0.95, 1.7, above) * smoothstep(0.50, 0.78, mid.b) * 0.75);
        s.broad = broad.r;
        s.lush = broad.g;
        s.fray = mid.b - 0.5;
        return s;
    }
    /// How much there is left of the height of what grows there. A lawn has no edge that
    /// anybody has drawn: it goes out and in by a metre or two, and what grows gets higher bit by bit.
    static float fsGrazed(float2 spot, float fray, float4x4 lawns) {
        float full = 1.0;
        for (int i = 0; i < 4; i++) { full = min(full, smoothstep(lawns[i].z, lawns[i].z + \(HareRules.edge), distance(spot, lawns[i].xy) + fray * 4.0)); }
        return mix(0.2, 1.0, full);
    }
    /// 0 for whatever stands in one of the bare places, or on a floor, or within `clear` metres of it.
    static float fsRoom(float2 spot, float clear, float4x4 bare, float4x4 floors) {
        float room = step(clear, fsOffFloors(spot, floors));
        for (int i = 0; i < 4; i++) { room *= step(bare[i].z + clear, distance(spot, bare[i].xy)); }
        return room;
    }
    /// 0 where somebody has dug up whatever grew there.
    static float fsWhole(float2 spot, texture2d<float> dug) {
        float2 dot = (spot * \(Float(Earthwork.fine)) + 0.5) / float2(dug.get_width(), dug.get_height());
        return step(dug.sample(fsEdge, dot, level(0)).r, \(Earthwork.torn));
    }
    /// How tall something stands that would be `tall`, and `most` if it was the tallest of
    /// its kind. Looking up at the sky brings the lens down among what grows, to so far
    /// `over` the ground. Then it stands lower the nearer it is, so that it ends below what
    /// is being looked at; and right in front there is nothing, because there a blade is a
    /// bar across the picture, and one flower is a fifth of it.
    static float fsLow(float tall, float most, float3 root, float3 eye, float over) {
        float low = tall * min((over + distance(root.xz, eye.xz) * 0.12) / most, 1.0);
        float3 near = float3(root.x, clamp(eye.y, root.y, root.y + low), root.z);
        return low * smoothstep(0.35, 1.2, distance(near, eye));
    }
    """

    /// Every blade is a blade. The mesh is only a crowd of them, each knowing
    /// its place in a grid that follows the camera in whole steps; a blade asks
    /// the ground what is there, stands on it, and folds itself away where
    /// grass would not grow. Nothing is stored and nothing is loaded.
    ///
    /// The mesh says: across (-1…1), how far up the blade, which blade of the tuft.
    static let bladeShape = """
    #pragma arguments
    \(meadowArguments)
    #pragma varyings
    float4 fsBlade;
    float3 fsOut;
    #pragma declaration
    \(meadowGrowth)
    #pragma body
    float2 fsCell = floor(scn_node.modelTransform[3].xz / meadow.x + 0.5) + _geometry.texcoords[1];
    float2 fsH = float2(fsRoll(fsCell), fsRoll(fsCell + 17.3));
    float2 fsTuft = (fsCell + fsH) * meadow.x;
    FsSpot fsS = fsGrows(fsTuft, meadowIsle, meadowGround, meadowCover, meadowNoise);
    float2 fsKey = fsCell + _geometry.position.z * float2(3.7, 9.1);
    float4 fsB = float4(fsRoll(fsKey + 5.1), fsRoll(fsKey + 23.7), fsRoll(fsKey + 51.3), fsRoll(fsKey + 87.9));
    // Turf spreads; dune grass stands in clumps with bare sand between.
    float2 fsSpot = fsTuft + (fsB.xy - 0.5) * meadow.x * mix(1.7, 0.42, fsS.sand);
    float fsGround = fsS.y - dot(fsS.up.xz, fsSpot - fsTuft) / fsS.up.y;
    float fsAway = distance(fsSpot, plantEye.xz);
    // Under it and not at it: where nothing grows there is nothing, even for a nought.
    float fsHere = float(fsRoll(fsCell + 41.9) < fsS.thick) * step(meadow.w, fsAway) * step(fsAway, meadow.y)
        * fsRoom(fsSpot, 0.30 * fsB.x, meadowBare, meadowFloors) * fsWhole(fsSpot, meadowDug);
    float fsRim = smoothstep(meadow.y, meadow.y * 0.62, fsAway);
    float fsMost = meadow.z * 1.64 * (1.0 + 0.85 * fsS.sand);
    float fsTall = fsMost * (0.375 + 0.625 * fsB.z) * (0.45 + 0.55 * fsS.lush) * (0.35 + 0.65 * fsRim) * fsGrazed(fsSpot, fsS.fray, meadowLawns);
    fsTall = fsLow(fsTall, fsMost, float3(fsSpot.x, fsGround, fsSpot.y), plantEye.xyz, plantReach.z);
    float fsTurn = fsB.w * 6.2831853;
    float2 fsAcross = float2(cos(fsTurn), sin(fsTurn));
    float2 fsBend = float2(-fsAcross.y, fsAcross.x);
    // No blade is ever quite edge-on: it would be there one frame and not the next.
    float2 fsLook2 = normalize(plantEye.xz - fsSpot + 1e-4);
    float2 fsFace = float2(fsLook2.y, -fsLook2.x);
    fsAcross = normalize(fsAcross + fsFace * (dot(fsAcross, fsFace) < 0.0 ? -0.9 : 0.9));
    float fsRise = _geometry.position.y;
    float fsLean = 0.22 + 0.86 * fsB.x;
    float fsWide = mix(0.0050 + 0.0042 * fsB.y, 0.0028 + 0.0018 * fsB.y, fsS.sand) * (1.0 + fsAway * 0.085) * (1.0 - 0.36 * fsRise);
    float3 fsAt = float3(fsSpot.x, fsGround - 0.02, fsSpot.y);
    fsAt.y += fsTall * fsRise * (1.0 - 0.30 * fsLean * fsRise);
    fsAt.xz += fsBend * (fsTall * fsLean * fsRise * fsRise) + fsAcross * (_geometry.position.x * fsWide);
    float3 fsBlow = fsWind(fsAt, float3(fsSpot.x, 0.0, fsSpot.y), fsRise * 0.85, windClock);
    fsAt += fsBlow * fsTall * 1.5;
    // Bends away from whoever is walking through it, both edges of it the same way: right under them each edge has a way of its own.
    float2 fsFrom = fsAt.xz - fsAcross * (_geometry.position.x * fsWide) - plantReach.xy;
    float fsNear = length(fsFrom), fsPush = smoothstep(0.70, 0.12, fsNear) * fsRise;
    fsAt.xz += fsFrom / max(fsNear, 0.12) * fsPush * 0.30;
    fsAt.y -= fsPush * fsTall * 0.55;
    out.fsBlade = float4(fsRise, fsS.broad * 0.65 + fsB.y * 0.35, step(0.86, fsB.w) + fsS.sand * 0.75, fsS.wood);
    out.fsOut = normalize(fsS.up * (0.75 + fsAway * 0.05) + float3(fsBend.x, 0.0, fsBend.y) * (0.30 * fsRise) + float3(fsAcross.x, 0.0, fsAcross.y) * _geometry.position.x * 0.38);
    fsAt = mix(float3(fsSpot.x, fsS.y - 3.0, fsSpot.y), fsAt, fsHere);
    _geometry.position.xyz = (scn_node.inverseModelTransform * float4(fsAt, 1.0)).xyz;
    """

    static let blade = """
    #pragma arguments
    float4 leafSky;
    #pragma body
    float3 fsRoot = mix(float3(0.030, 0.050, 0.013), float3(0.060, 0.062, 0.020), in.fsBlade.y);
    float3 fsTip = mix(float3(0.095, 0.185, 0.030), float3(0.255, 0.270, 0.070), in.fsBlade.y);
    float3 fsStraw = float3(0.36, 0.30, 0.15);
    float3 fsColor = mix(fsRoot, mix(fsTip, fsStraw, saturate(in.fsBlade.z) * 0.8), smoothstep(0.0, 0.95, in.fsBlade.x));
    fsColor *= mix(1.0, 0.72, in.fsBlade.w);
    _surface.diffuse = float4(fsColor, 1.0);
    _surface.normal = normalize((scn_frame.viewTransform * float4(in.fsOut, 0.0)).xyz);
    _surface.emission = float4(fsColor * leafSky.rgb * 0.95, 1.0);
    """

    /// Flowers, in drifts: photographed plants on crossed cards.
    static let flowerShape = """
    #pragma arguments
    \(meadowArguments)
    #pragma varyings
    \(plantVaryings)
    #pragma declaration
    \(meadowGrowth)
    #pragma body
    float2 fsCell = floor(scn_node.modelTransform[3].xz / meadow.x + 0.5) + _geometry.texcoords[1];
    float4 fsH = float4(fsRoll(fsCell), fsRoll(fsCell + 17.3), fsRoll(fsCell + 41.9), fsRoll(fsCell + 73.1));
    float2 fsSpot = (fsCell + fsH.xy) * meadow.x;
    FsSpot fsS = fsGrows(fsSpot, meadowIsle, meadowGround, meadowCover, meadowNoise);
    float fsDrift = meadowNoise.sample(fsOver, fsSpot * 0.027 + 0.37, level(0)).r;
    float fsPick = fsDrift > 0.5 ? (fsH.w > 0.35 ? 6.0 : 4.0) : 5.0;
    float fsWanted = max(smoothstep(0.58, 0.74, fsDrift), smoothstep(0.36, 0.24, fsDrift) * 0.6) * fsS.thick * (1.0 - fsS.sand);
    float fsAway = distance(fsSpot, plantEye.xz);
    float fsHere = float(fsH.z < fsWanted) * step(fsAway, meadow.y) * fsRoom(fsSpot, 0.44, meadowBare, meadowFloors) * fsWhole(fsSpot, meadowDug);
    float fsTall = meadow.z * (0.66 + 0.62 * fsH.w) * smoothstep(meadow.y, meadow.y * 0.7, fsAway) * (fsPick == 5.0 ? 1.35 : 1.0) * fsGrazed(fsSpot, fsS.fray, meadowLawns);
    fsTall = fsLow(fsTall, meadow.z * 1.28 * 1.35, float3(fsSpot.x, fsS.y, fsSpot.y), plantEye.xyz, plantReach.z);
    float fsTurn = fsH.y * 6.2831853 + _geometry.position.z * 1.0471976;
    float2 fsAcross = float2(cos(fsTurn), sin(fsTurn));
    float fsRise = _geometry.position.y;
    float3 fsAt = float3(fsSpot.x, fsS.y - 0.05 * fsTall, fsSpot.y);
    fsAt.xz += fsAcross * _geometry.position.x * fsTall * 1.30;
    fsAt.y -= dot(fsS.up.xz, fsAcross * _geometry.position.x * fsTall * 1.30) / fsS.up.y;
    fsAt += (fsS.up * 0.35 + float3(0.0, 0.65, 0.0) + float3(-fsAcross.y, 0.0, fsAcross.x) * (_geometry.position.z - 1.0) * 0.30) * fsRise * fsTall;
    fsAt += fsWind(fsAt, float3(fsSpot.x, 0.0, fsSpot.y), fsRise * 0.55, windClock) * fsTall;
    out.fsUV = float3((fmod(fsPick, 4.0) + _geometry.position.x + 0.5) * 0.25, (floor(fsPick * 0.25) + 1.0 - fsRise) * 0.5, 5.0);
    out.fsLook = float4(_geometry.position.x * 2.0, fsS.broad, 1.0, fsRise);
    out.fsOut = normalize(fsS.up + float3(fsAcross.y, 0.0, -fsAcross.x) * 0.12);
    out.fsFrom = float4(0.0);
    out.fsLine = float3(0.0);
    fsAt = mix(float3(fsSpot.x, fsS.y - 3.0, fsSpot.y), fsAt, fsHere);
    _geometry.position.xyz = (scn_node.inverseModelTransform * float4(fsAt, 1.0)).xyz;
    """

    static let flowers = """
    #pragma arguments
    texture2d_array<float> leafSheets;
    float4 leafSky;
    #pragma body
    constexpr sampler fsLeaf(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float4 fsC = leafSheets.sample(fsLeaf, in.fsUV.xy, 5);
    float2 fsPx = dfdx(in.fsUV.xy) * leafSheets.get_width(), fsPy = dfdy(in.fsUV.xy) * leafSheets.get_height();
    float fsLod = max(0.5 * log2(max(dot(fsPx, fsPx), dot(fsPy, fsPy)) + 1e-8), 0.0);
    float fsFoot = smoothstep(0.0, 0.20, in.fsLook.w + 0.10 - 0.22 * in.fsLook.x * in.fsLook.x);
    if (fsC.a * fsFoot < mix(0.50, 0.26, saturate(fsLod * 0.28))) { discard_fragment(); }
    float fsPetal = smoothstep(0.02, 0.10, fsC.r - fsC.g) * smoothstep(0.0, 0.08, fsC.b - fsC.g);
    float3 fsColor = mix(fsC.rgb * float3(1.10, 1.22, 0.80), fsC.rgb * 1.7, fsPetal) * mix(0.40, 1.10, smoothstep(0.0, 0.7, in.fsLook.w));
    _surface.diffuse = float4(fsColor, 1.0);
    _surface.normal = normalize((scn_frame.viewTransform * float4(in.fsOut, 0.0)).xyz);
    _surface.emission = float4(fsColor * leafSky.rgb * 0.95, 1.0);
    """
}
