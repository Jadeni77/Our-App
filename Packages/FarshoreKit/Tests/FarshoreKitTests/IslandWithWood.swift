import Foundation
@testable import FarshoreKit

/// An island somebody has played on, exactly as the first version that knew of wood and stone
/// left it on the phone (2026-12-25). Not made here, for the same reason as `OldIsland`.
///
/// Eight sticks and eight stones were picked up on it. A second fire was built at
/// (251.5, 270.25), a stick was put on it, and the one at the landing was put out, which gave
/// five stones back.
///
/// **There is one of these for every version there has been.** A version is frozen from the
/// first time it opens an island on somebody's phone. If one of these does not open any more,
/// something has been added to a record without a new version for it, and theirs will not open
/// either.
enum IslandWithWood {
    static let secondID = UUID(uuidString: "D101E10F-A4EC-4972-B78B-80B170A96063")!
    static let left = Stock(wood: 3, stone: 8)

    /// A copy of the file, for a test to open and write in.
    static func copy() throws -> URL { try OldIsland.unpacked(file) }

    private static let file = """
        7Z0JPJRf+/9nY8yYmTO2xoSypIjsWUIZjN1gxl5oYixZxi7tJJWkpKRFRYvSpkWbSlQUSou+otImpZ22b4v85x7KCN/n/3u+z//3PM/rf94vLnOd63zOuc5933P3utxOw/FwiUjkKYfy46O5icqGKCoKg0FZKS
        ujUCis4FsWNYC04BvX/xppR/e/RqNGBovSWfUnGRFj61GATn5DJpJsJI9LmhE7iYoSrRKW+Bq8k3ituLlYuRgNFyvoBIFA/hnSVKXxNGd9dJpXREwIb45/kCebweIwbDwd3VgcT7Yjyz7Ii+Xo4cUMYjFcmYwh
        UVkbtqCVqdzXSdmRZcv0Vf4Hoyi7sZSHjqSs4S8M2ri5uCAjWjuyGGw/ZQbHRjNtnBSeNl192CSDPOO5MQnc4MQIfoxnRDQvIZEbHeuIdBOdQqY/zWHyG3mA3/MUZOjp6MrkeDJc3YdNU4GKp3kJ0nT86zQZSY
        nh/PghOUr/3+Uooh4mQYaXp4Mbe9jssEBwpgXZqUX8PnOQvzvbzYbJ4TjaenKChPOLhqUGJfYPhMPkJNJHM41AwdPcBFloDZOFjRvLk+nriVwGw+VB/Ys8hpEOk8mgXpppKDKe5ijIZewwuVh7sWxdmMMfEPAX
        ifyuGyaLgS6ac0l4GlOQAW2YDPpO5XDzU/5i/sGqEa8QwdxJkoK5FX7NbePAYNkzg/xFejva9s/dFyMPnvYvBMJp++LIm0a0g2baaCKepi+44wQlcmdF8YbeCIa2kPon9mRYuzCHvXUI3i7uzoLEPJn2TLayO9
        vRFbnsnZl+2oIIk+X5M4S4bu6irvCe481gC7JlK2umTyPgaerq6AzGkOREX0uOmNDfSeXnmRFpGrhURBoHXcUi7SLvM5HWgVuWnYsbw/PXPD8XLTKLSJPIHCKtv2YQaRPc1dl+9kyWsrWLm7WyZpqTBJ6moIBO
        j+w7gn1XQf8P4uDj9vMK+ecPWd8Inn7uTJFGgcLR029Iw8AUyFERvSYHHVsXL1cWp38xLLw4cjVwhUvxD3J1s2W62AjSZoq+JgxalGhEcO0HCQ+kYAnIgJrzxPE0FRV0GuPngExPhi3DkzHwSuL3wfrbkaG8mW
        wOcomNcKC8vAbOi4bB5MmaSKO7iyOnf/I0opjw2k7z6Z+9Xy+Qi77G/5bBQATJQeRs/D7/b9dKEMfLXdBJ5NS5Mnx/uppptjg8TVMTnW7Tl4wdg80RXJRMHze2i+1gT3xwQoNif+vaEQ4rOLjKv94iglZHjguD
        ZcvgcJieIov5bW2CA91/tXOxfctYMHgZHHcmy3awJzb8MoSxv3XXcHXzYv3jdfW96Qe9c50F9+qhixK8Eh7aX2tM18AIb9hL5g1eo7sLw4bpKshtaAtu+LX+iv/rT5vgLccc2urlbjtMX99fd0I/hs+v1/6/3R
        //mUOVFoLG07S00OmLBh8qwb9pDkz2by52+IPUF/yPviLQvyr4f7WBQCAQCAQCgUAgEAgE8p8C8mxeipSOAg2gAIQAPcp3ymXKOspMihb5E7mKnE32IauSXpNOCrpAIBAIBAKBQCAQyN/ESIqIIhDQOBRNW1tM
        p+fN4oREfgyPsihPqyByxrb0o3Ieod9yJ16Y0b297Dp7QoHx22eFj74cN6QiKoJQpdPzSlcomlApdW/pRqZc0fMaxtYSm2dDRGCQSEco0vwx9tI1H7e7GWsm12ZRYlcMEVEGiSYJRXeO3gvd1O7YVlRtOuWxhw
        pjiIg8SKQtFJVLz+4qM3Fz2zrDwJpFOz53iIg0SKQlFDll3p7emuTKy4iqDSc13741RCQ5SDRRKCJQNVWOB7mk7zybGejkcUthiIg4SKQpFFVcMu/9ut72YPrTgH0zzuV8HCIiDBJpCEVW3Z969SytnhccOud8
        QNbQ5XeRgUS/SA4RvaxP4fNDtJ7Xdkafd5x/jkxfbbT/lfMQDX6Qpg7R1BSHWrAbWUvzDVkXP1dcdByiER+kuYJoyFxlD7aS89yjy4PUVi0YaztEIzZIcxnRzLk/lR401WrN6R0KaPPuldghGtwgTS2ioc55tL
        xO0yE9J6VDR3VvSMgQDXaQpgbRqNTS9BY22n4vSF/+PNnSbOMQDWaQ5hKiSX0wmV7aaUU+KV0bUDZ2+tkhGvQgzUVEc7R302zHOMeuU5SGF0/eiLv9riGDChQGKKOAMpgN70UQCAQCgUAgEAgEAvn/FQc0BYVG
        43A4jAQGpaStjcEIKuuZyK+pkG/UO7R4MDc6NjQinpe10b9SoclX6uwHrCUln6T7e6XthhGMJCjOcXgJvHAknZ7XJ5FvK36scCqr2Hbhz58D3kA/AjtfOcafWLn4cOzemcG/Dyjoyvzb60Oe/2NBIArkgTrBDw
        gEAoFAIBAIBAKBQCD/YwyxREHN3/dEHqvT80YReSSPdssevdLI+l1FFojUOpA/8/e6fjIaEfX9QQxWDPkNgfAvLQKfeoRfxTNVM8dte26iwu39XWaE6Zchc+EQGTLZaZdcZf91TjLbFq3jTXmx9OmQ5/+CLNHg
        JkrwBYFAIBAIBAKBQCAQCOS/Bm20BApNwKuRtXGMy/z5Hro59FBufEI4P543Sc9g6N//x6LwwA4F7MAzcBPsA+lgBsiFRxECgUAgEAgEAoFAIJChyKLFUJoSaLv+OtuemxjOi5eS6sGIodQk0CIfUCIHKoWfoy
        cCqUcgpkug+z7/RJ7WgxVD6Q4S9X0yDkYaJ4aaIEH4OYkPPz4qRKCX+S0XGSzS7VcunFheTAiWhhEO+rPRPYobzIvmxSRihM//Se0oUjs8ixAIBAKBQCAQCOS/n0y6oMLyWhnFNDI1mWxjYzbJTI9pO8nI2Nhm
        kjWDYTjJzsjAyMxU39bWlGk2KzYqIiFRT68FjcHixMTxEgSiJJkCqFLE0UHUcSyOOy8+QdCBFxPMc+XOiYhOiraL50bzUvjxkd5IiB8TRB3D4nASBVWWKz+EF9Xf6hgiqLYiQiME3vT+sGdqLC+IKh0kKPOSEv
        ne3OCkpGgXXjIvKog6dpgRHLgJ4bwE24gwXkLi8HPYhPOCIxOSop15qUFU+ohDBFGVBq1j6AKUR9T2O1Ji74tIXgY6ejp63hzhJ8h7GARRfZMNYzkuDg5akbrWqfrBUV6s8NQ430j3MP9wZkxcWEpMqKetsVZY
        sjWfPcdbyy/ez8eRZWzsre8fkmBgG+zKNnWIjzO2d082CTGxTXCNCLd2C3VyMA2ztAyiansbW4c5MU0cIo2NdKNdzcz0/E2jfGelerBj5/AM46K1Euz93HT5k2clz02wbJKWkZUbRZOnBwwqgoOoUkPq38DBJX
        vAoOLajar8qlNKVtqOuG/Wh/LamfN8TTY1WzzQHifFHHtgX9Xh9ztaBF34jJM8ncKtKBu9Zpyi3hTe3Vi06eNVpac7InCbtmvcNRV0uZm3evTEW40qlZmo02VfFu8Lxn3LMdz0+Mrqeoe1yyvHqQm6ELJ9D7K+
        VOBqaW+S0rYojvdT9c131etKKNvK8uy0fP2DikVJoBRQ1qhgFB+VgdqNqkU9QWPR49GaaC20PtoUPQW9Hn0RfRV9F/0W/QNDwuhi2JgkTEHfOwDz8xP5FAa/MzCbhPU/ZhZK8AWB/D9gswIae9xilQ9hjifz+N
        Skb5/u+0hbeaNtbPMLMtS5E7QIzpiWlpuJN0122pSY37qPfmLqe0FPWypR3uqiR9pii21TLphOTXKXle0y2yOleq3srMc9udxlix+ant8SiFklr/cgpYJ9ovTaohdber+fKC2tekLB5eUBDFo86ny6kulDRqmD
        78wv2JhtKXbpt4ICXtYEOlpfb3bPfbiv9GjpkjSWVX5MvPxcRlfIvivxPNsJSij0RenKRtrOkAoPrIHGdbmv1a9jJ4yzIe6sdpcnPJlp0V4dFWtN1l68NJZmVHX/nfNJ/JjFD6pmz6EaV4+/Q7w70/w7/Qd+67
        KAMoXApZVV5rESOVXL3unPp0x4aPHd6rGDRafL6TUH20fd3HCPwb4ca5DTvtaazQpdO5Ft/8JRLUL185qnIeqpGVHqbnmv28W6pVts2lTfrrVp1/iyZYvysyti3ZY28rkeG6+56O4GCQqGaxxD2QWJoUaGWze6
        b3oY/WFOG17O6HoVSmYKQ/GiTdhzg6PbTWsVEvH3vbdrF7U+IeEU7ZrTH8/Q8g2YHtJTfIOIc97/VXy1Yfgjh/mMOL9xJ7/oSG64ffLwM73s9Mfa207UWB668Zb0eOZig6Ziq317nyw4KcaoYKQ8R1sW0T5kTi
        9ya8GU4Cc1EnyLSK5JxkYnz74PVXUp23vR5EF3vr2hg5y/Y7Sn8WWG0U0QY6NGuD5W+kZGbfc1yT/yG05swnga+NYdr0JtScSPe5S/tnhvGxHLpZIyVZpYZnWctKz1p1iLtv/x7MT4KUvK8x9wC17r7k7dctvb
        MiaS9W3zY/H6l6dvan3+YnnQWF78Ahe382q2bf3L/Scmqvb6p3WnPyZVPmhpSpe5qUXMkrwQaJufnX6DsgMff+3l9OfMx2LFd3Uosxr2p7pqTp9Jyl76QcEtXv6++ZgkeaxiTqysEnq17nOJzFmd8t6FUxr0De
        57vY71LvHNKT12rIhiP85XRjlCK8RqfAjD2CtC+moR09OCKBOnDbq50i6ZmnpyxO3U3VyNlWsM1d2JvDveM4My/mzx+GEkN1O5GneFeEm1qf7jFzWb9WKXdgWaxO/debgqWExv2i50/ba3B7quamroxOw/UoxL
        lC889E6rkb6n8EXCUnqm/K3v58Trx27MkGeOqlFKWbh+6aNmTmHgM4t6OYL5weMWXNQMema49SgSw59SnOJOno79llE9T2+C4iqn2PMzXLjs5ZzNxh6Wa09O3JMsHxd+Rv/5/m7fljcvqJcKf+ye9BCjta5s22
        jbbYeSW6U60mgdMUv8Y22UGvCgiZOXXBxntDV5d8DxNDD6Ie3hMhQuwqd1SZsTf8eKRNTt+i0fz9nxY+3KH1S7VBikM2N8rsw/0ex1Ts+27vsrYlgw1WzTtgU47kKxlQ8Dt7+L9CVVpqkXnHtQzfYVr+eKhZqP
        6fJhTBqvfrc0znhuOq9olna8i6TzLDu95yk+k8UPrN0t3hB2osDkUarPkek3ts5ZdkPs6KjRWl3mZ9NGb6ts614W6hnoOL1AseDTjNUJgagVzhW3Ymoi8ki7Tyi/XrxJfGp42fbD5+q6FaiE72+5rnc+yeGPHL
        Aqf3CfSnwxylfypfXhtzMtXHYlfyj4rLT0mQqpUXyOqeIYk8zaVTqfDKKdwxvLlhSGlxhk02rOkY13rBh1R1rV6XoA/35+1+63WzttroVcb5M6YVL9ZNKfeW1STTISHx+8C5EvpRS9oJYeusIqWlDtHmdEKXJy
        fn/07kO6URdtzqhT65ruPE/2mlwkQRttx23MP+Sv4+Z/rN3kEmdDb+fz1Fbd9DNKWyOrtlFye7Mumz+8pNc933br6ss9rqETXCXUam/NaUBnEUb9cSwn6tWKrrYlxhbhTz7teVkY8cz4zjLJB6fbnkm+7dBR+M
        Z9c3rD59dTKp5ds2y8tdA+7rHqsYW6x1SrD1G5cbLB076exDpSq/fUhsk17Tj13YprupSVYXTtOk4/u0X9w7HmZq4pxv5wPN7ucdeid42RdWViUxd/iGyzDXlnOv/YCkrO/i+4qQfOsK9x9R9gti1t/27PVzta
        uVj3wtOxezPkt5af9/HgnYzZo5aqJJvfzNE4VHLYcsmCdT7fZy+V1VKQe8mKyjs8docv7eG8AgV26Sda73iLhgXSOtXqe9SsJDIbye9XKN1aZ83JnW7TqUfym9DwMbb1i6MqNdfBdjzRY4Vd4ixqXs72CKPCnO
        IdnfJT8nNKZMLH3y554HWvfYYpVu428WXjh4owI+OTqv6J2Csqlu7xBnHmNP0VNBsef+1R3w+OJzfIbupO8A6sXr/BWmtHPTtiNr7+8nYNE8PgiZHj4g012d7R4+SMDD7MjVkYFbOg2IxfrdbY233gDd9i2+Ef
        Nffmyy8tnpTBUL7oill+k0NaQiJbTgvmFBR4ZVyMmi2vlPw+/vIZf8pJIxUMvWORPXrjGK/yBnkvhWVr82Vzj5Xl5xLvSN8uOzsv4u3mCPvQ/cnbY8cxM3aogRk+llajDqomz8iX+jjTVGlM18wfXsDf/MPiP2
        cduXvQwu/Gq8x1y7StOJKHGmMMfHpn+U9f+KbuzP1e/9g3Ny6plF/0V0lZtu/cjtmKiqV22uXsI/J31e8AL7WxB2s6fVedusO6+OP27HFaDu8n33bwzi03+XovL6mdcWSrha3xmmURY66W5HV6+luVePSEju3a
        /2n1nHXWZkV8jcnmWfeOh0sfmRWuR8hbI+O8ZNrxCSqdf5xTmvBoI9LspP3haV2E7uHK4r1KzRO4n2icqQFf7697HZnzOev9uYWxBq9TDIt5PcvDzUzGt7bJ17a2eMgnaTfknLhxOOVgStTmRV07lj15X/PGd/
        aUGj381W3vA+q+xql0HKPNyvBbxr+8X4UbumBxw5Sc17V3gL6zhGEkxWCf/F3pV7V6LyW7n5Y3fN20JfPU9CuOnl84BdfY2Qvor4+tn+98bc3RdsVJJXKJ4wuZH/3eLK7tTOI9fD3OV/r0vnvar1qe33LUbsq7
        UUYrMtl17NgSXvak0Z9eyU9tOF9GY34577Bdv/sj92259ruHHPBMqbJXVz2gZkxb08uO+RJmyUQlc7knvvRJLy8fPuhxLaw2dqFx/DmNzPcub7WqDSO4z//MLOJ9DbQk6RFcet8R3tctffniisrTuPG5pwrp5+
        9JWS790bTlneaHCeILf6xPo18kpZ3avLFKdtHaPXkvnh68vNfycfTEvONyXwpWhO2K2smV3roiK9zr4rfchj1si0a/qlGh43bad6zm3jQ2DN670nv97vHqE9TtQ0P1Nird2+ZfsP/6j4XxJNyZ5s82PJeq+tdz
        CnKaq/30lpHG7w1R1VQ1dFhslGd/xe7IxiiV1Xm9quZXxsQvVlTbtqZxzc0glZWVKhvoObn09TfoeZ3XPoStLQi516QXisu75hISqh8TqmKz8VtBeYNaQ2iHY4dfByph+Zdro8IUwjaHbw7VOrL+Tl2U3PGNx3
        nHy4+XROm2fmptO1pYFjAzyThXqSZn5q0Wj1fyyYrmaVdDjrbMMF5deDH/KCVZ52XIPj9QURBQFROyLTSljF/GP/LtzokW7+Rpd2sWnh8TNi10Gm9aWGWIW9mElqOv1M0PJyRfbbs9tSowXPdIxaumc9VtsxbV
        nLv1I2vBiZ7J3wK/9bb2hi6q/5HTE/AN/U3qm/63kk/OWwpfXl31UHFL3r6O2Sf9D+a8jw08mDb9skeM2YlN0y9YVkd3fIrjJxy4h35j+WbBm7H3uG80PkulpFecrz9Tl/Jo3ruW+Trbat06SrqXfk88V6D7VC
        sVX7mF3+HT/fl95ZNFjYeejm036XZ7X/Gnzxf+n2P/XPmdlyaRfZ64RVli7XaJ+xlvrEHRhjUaJLmbSxWLrDRkd0saip24rnxPS5s2Rua4hHlGY4ZuxqGMQ0v5Gb20c3LXiA8ItIxFhN5RTA9pnodcxcqULM3H
        7nEnC8bnyNqvDL7UNSuzQN17ueGlllm7TH32SwfMWuWr9ceKMTe0jJcz4nIdLoV2+XWZdYl1MeNK/sw6OX2+6/wAC82t0m4rwy4mPE7tmteF12Q4rRN3wO6qYq9dp73Laccui4h8I/vZ+d5On52Bw75dk29OiT
        h7jDHXdW7AXJu5nNYJZyeVO33btfImb+Pl7Ia6LdqX1+6/fOGpUepOC/8xWqs3GLZrp2bNmLih3jNQWzd3Q13909DUXfMrv6efsVnouNCvTb1y4tvcz3UHuqe1XyDuKCOWSGTt1MjaLe9kou5B35vtfWS9Iq9Y
        2nOURopmitZnjZWypdre+RrO6586HT0SmOrQsv07I9U6lZXKaCk6s/PM/lfsQC//9T1Om+Pdv1TEO5gVK3JeTzyUVbq/tPTgptlbptgplbDcDW9HTfa5ypmw99KLqHJ2wO6D7m85PnvBnn23J7+Y8lH/o+ZHua
        QTX3fNtbbcu5Xtti+sKeFF6oHVf7g5X5cuR7daRZfl79wV0eJ/ythmeumk5k3l3455tWJbZ0evOs6a53J3T/Qf/uU9/puT3b9VJDuYFyvd+rF3wZ4FOxcUF/5x7va18GeJdhuSvJqTOKtvzXtx9uPUudMsGW5N
        nI9GCw4G7qr4MPqs96Fblqd9gg7xr/dun1bKbzJ5Of1D7cdpnbqdB74u7JnXg+8pXtiinHm1TOFMbtTO0ReypexO69fJB2cbjh99K1s1OF//7h6jDnrTycY7s18ZtWaD7EOrODURT/Z3FcZV4ThG5hu7QmnvRx
        2taLn1ik8xyLua2yGfsMWsqmGy5NXRCVMzeuXHt4ZemLyo43Gv8P//k6esR4Fu8ATcBjXgBNgDNoIsMA9EgQDAAtOAHlAB0gBL+UB5SrlNuUQpp+wWCCAQCAQCgUAgEAgEAvm7AHkCCoMioAlo6tQ0jNw4FJmG
        NEgQ0GjU1DQpOcoooYsWulisLEVO1MfIUGRFfAxGhizT5xOEcRmytMhoVGmylIgLpMhUEZdCJQMRlwzIFBGXRCGTRVxJMpkk4hJJZEkRlyBJJoq4EkQyQcTFE8gSIq64BBkv4orhyeIiLk6cLCbiYsXIOBEXgy
        Nh+9y+9ZIxIqvHYEjofpeAjITU/3LkKyjwFNSBQ2AdSAWBwAZoCBbaTWmmnKEUUTIpkRR3ymTKaHIvuV3QFQKBQCAQCAQCgUAg/07ochRBWYcioNB4oT81HSP879/03jbRZUcINUfSZUYIXX1Mlx4hVFVNlxoh
        VKFGp44QOnaeDkYIHcykU0YIlZTTySOEigrppBFCm57SJUcIrYulE0cIrbpJJ4wQWjaaLjFCaHECHT9CaK48XXyEUMJMutgIoShVOm6EUMgROnaEkHceHTNCyMiWjh4+pPulBqn/MeA6CjwQGAgEAoFAIBAIBA
        KBQCD/FZAxYoJSnz51yZzgRF5C4lg04lpOXRLMj9bhxsZG8XRCEnX6YjqJfH4UUaCRB/Eo8B18Au/AC9AO2sAdcBM0gBpwHpwGx8BBsAcUgy0gH6wBWSADLARzBAIIBAKBQCAQCAQCgUAgf4EYFo2WkxdaGmJl
        RyFWRk5oZYVWBrHS0oiVkkIslYpYABBLoSCWTEYsiYRYSUnEEomIJRAQKyGBWDweseLiiBUTQywOh1gsFrEYDBZLICD1vxwoQOr/z6AbvAbPwRPQBlpAE2gEdeASOA8qwHFwGOwHJaAYFIICeAYhEAgEAoFAIB
        AIBAL5V4HDotByiJFFjAxipBEjhRgqYgBiKIghI4aEGEnEEBFDQIwEYvCIEUeMGGJwiMEiRlD/o2D9D4FAIBAIBAKBQCAQyL+1/icg9T8Bqf8JSP1PQOp/AlL/E5D6n4DU/wSk/icg9T8Bqf8JSP1PQOp/AlL/
        E5D6n4DU/wSk/icg9T8Bqf8JSP1PQMPn/xAIBAKBQCAQCAQCgfzb6///zef/S1DgG/gI3oJOQfV/HzSDG6BeUPtXglPgKDggqPyLwGawHqwGKwRdIRAIBAKBQCAQCAQCgfzPEW7GF27/xwi3/2OE2/8xwu3/GO
        H2f4xw+z9GuP0fI9z+jxFu/8cIt/9jhNv/McLt/xjh9n+McPs/Rrj9HyPc/o8Rbv/HCLf/Y/q3/+OwaAIGPv+HQCAQCAQCgUAgEAjk38f/6vN/yjsU+ACegVZwVVDvHwW7wUaQDRaBeMADvsAZTAX6YBygASKl
        R9AVAoFAIBAIBAKBQCCQ/3hIWDyacZk/30PvbZPcgNMcKTvgXH0sM+BUVUsPOBVqUgPOsfPUAedgJhhwSsopA05RIXnA2fSUNOCsi5UccFbdJA44y0YTBpzFCRIDzlx5/ICTMFN8wIlSFRtwQo7gBhzvPOyAY2
        SLkcTiCUJH90sNUv9jQAsKtAsMBAKBQCAQCAQCgUAgkP8uiFg6ek5wIi8hEaOAtSQE86N1uLGxUTydkESdvnadRD4/6v8A
        """
}
