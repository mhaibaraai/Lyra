import Foundation

/// Custom 3DES-EDE3-ECB cipher matching QQ Music's QRC lyric encryption.
/// Standard FIPS-46 DES (CommonCrypto) cannot decrypt QRC payloads because QQ's
/// encoder uses non-standard bit permutations and S-box row/column indexing.
enum QQCustom3DES {
    static let qrcKey = Array("!@#)(*$%123ZXC!@!@#)(NHL".utf8)

    private static let sbox: [[Int]] = [
        [
            14, 4, 13, 1, 2, 15, 11, 8, 3, 10, 6, 12, 5, 9, 0, 7,
            0, 15, 7, 4, 14, 2, 13, 1, 10, 6, 12, 11, 9, 5, 3, 8,
            4, 1, 14, 8, 13, 6, 2, 11, 15, 12, 9, 7, 3, 10, 5, 0,
            15, 12, 8, 2, 4, 9, 1, 7, 5, 11, 3, 14, 10, 0, 6, 13,
        ],
        [
            15, 1, 8, 14, 6, 11, 3, 4, 9, 7, 2, 13, 12, 0, 5, 10,
            3, 13, 4, 7, 15, 2, 8, 15, 12, 0, 1, 10, 6, 9, 11, 5,
            0, 14, 7, 11, 10, 4, 13, 1, 5, 8, 12, 6, 9, 3, 2, 15,
            13, 8, 10, 1, 3, 15, 4, 2, 11, 6, 7, 12, 0, 5, 14, 9,
        ],
        [
            10, 0, 9, 14, 6, 3, 15, 5, 1, 13, 12, 7, 11, 4, 2, 8,
            13, 7, 0, 9, 3, 4, 6, 10, 2, 8, 5, 14, 12, 11, 15, 1,
            13, 6, 4, 9, 8, 15, 3, 0, 11, 1, 2, 12, 5, 10, 14, 7,
            1, 10, 13, 0, 6, 9, 8, 7, 4, 15, 14, 3, 11, 5, 2, 12,
        ],
        [
            7, 13, 14, 3, 0, 6, 9, 10, 1, 2, 8, 5, 11, 12, 4, 15,
            13, 8, 11, 5, 6, 15, 0, 3, 4, 7, 2, 12, 1, 10, 14, 9,
            10, 6, 9, 0, 12, 11, 7, 13, 15, 1, 3, 14, 5, 2, 8, 4,
            3, 15, 0, 6, 10, 10, 13, 8, 9, 4, 5, 11, 12, 7, 2, 14,
        ],
        [
            2, 12, 4, 1, 7, 10, 11, 6, 8, 5, 3, 15, 13, 0, 14, 9,
            14, 11, 2, 12, 4, 7, 13, 1, 5, 0, 15, 10, 3, 9, 8, 6,
            4, 2, 1, 11, 10, 13, 7, 8, 15, 9, 12, 5, 6, 3, 0, 14,
            11, 8, 12, 7, 1, 14, 2, 13, 6, 15, 0, 9, 10, 4, 5, 3,
        ],
        [
            12, 1, 10, 15, 9, 2, 6, 8, 0, 13, 3, 4, 14, 7, 5, 11,
            10, 15, 4, 2, 7, 12, 9, 5, 6, 1, 13, 14, 0, 11, 3, 8,
            9, 14, 15, 5, 2, 8, 12, 3, 7, 0, 4, 10, 1, 13, 11, 6,
            4, 3, 2, 12, 9, 5, 15, 10, 11, 14, 1, 7, 6, 0, 8, 13,
        ],
        [
            4, 11, 2, 14, 15, 0, 8, 13, 3, 12, 9, 7, 5, 10, 6, 1,
            13, 0, 11, 7, 4, 9, 1, 10, 14, 3, 5, 12, 2, 15, 8, 6,
            1, 4, 11, 13, 12, 3, 7, 14, 10, 15, 6, 8, 0, 5, 9, 2,
            6, 11, 13, 8, 1, 4, 10, 7, 9, 5, 0, 15, 14, 2, 3, 12,
        ],
        [
            13, 2, 8, 4, 6, 15, 11, 1, 10, 9, 3, 14, 5, 0, 12, 7,
            1, 15, 13, 8, 10, 3, 7, 4, 12, 5, 6, 11, 0, 14, 9, 2,
            7, 11, 4, 1, 9, 12, 14, 2, 0, 6, 10, 13, 15, 3, 5, 8,
            2, 1, 14, 7, 4, 10, 8, 13, 15, 12, 9, 0, 3, 5, 6, 11,
        ],
    ]

    private static let keyRndShift: [UInt32] = [1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1]
    private static let keyPermC: [Int] = [
        56, 48, 40, 32, 24, 16, 8, 0, 57, 49, 41, 33, 25, 17, 9, 1,
        58, 50, 42, 34, 26, 18, 10, 2, 59, 51, 43, 35,
    ]
    private static let keyPermD: [Int] = [
        62, 54, 46, 38, 30, 22, 14, 6, 61, 53, 45, 37, 29, 21, 13, 5,
        60, 52, 44, 36, 28, 20, 12, 4, 27, 19, 11, 3,
    ]
    private static let keyCompression: [Int] = [
        13, 16, 10, 23, 0, 4, 2, 27, 14, 5, 20, 9, 22, 18, 11, 3,
        25, 7, 15, 6, 26, 19, 12, 1, 40, 51, 30, 36, 46, 54, 29, 39,
        50, 44, 32, 47, 43, 48, 38, 55, 33, 52, 45, 41, 49, 35, 28, 31,
    ]
    private static let ipTable0: [Int] = [
        57, 49, 41, 33, 25, 17, 9, 1, 59, 51, 43, 35, 27, 19, 11, 3,
        61, 53, 45, 37, 29, 21, 13, 5, 63, 55, 47, 39, 31, 23, 15, 7,
    ]
    private static let ipTable1: [Int] = [
        56, 48, 40, 32, 24, 16, 8, 0, 58, 50, 42, 34, 26, 18, 10, 2,
        60, 52, 44, 36, 28, 20, 12, 4, 62, 54, 46, 38, 30, 22, 14, 6,
    ]
    private static let invOrder: [Int] = [3, 2, 1, 0, 7, 6, 5, 4]
    private static let pBox: [Int] = [
        15, 6, 19, 20, 28, 11, 27, 16, 0, 14, 22, 25, 4, 17, 30, 9,
        1, 7, 23, 13, 31, 26, 2, 8, 18, 12, 29, 5, 21, 10, 3, 24,
    ]
    private static let defaultDecryptSchedules: [[RoundKey]] = [
        keySchedule(Array(qrcKey[16..<24]), decrypt: true),
        keySchedule(Array(qrcKey[8..<16]), decrypt: false),
        keySchedule(Array(qrcKey[0..<8]), decrypt: true),
    ]
    private static let defaultEncryptSchedules: [[RoundKey]] = [
        keySchedule(Array(qrcKey[0..<8]), decrypt: false),
        keySchedule(Array(qrcKey[8..<16]), decrypt: true),
        keySchedule(Array(qrcKey[16..<24]), decrypt: false),
    ]

    private typealias RoundKey = (Int, Int, Int, Int, Int, Int)

    private static func bitnum(_ a: [UInt8], _ b: Int, _ c: Int) -> UInt32 {
        UInt32((a[(b / 32) * 4 + 3 - (b % 32) / 8] >> (7 - b % 8)) & 1) << c
    }

    private static func bitnumIntr(_ a: UInt32, _ b: Int, _ c: Int) -> UInt32 {
        ((a >> (31 - b)) & 1) << c
    }

    private static func bitnumIntl(_ a: UInt32, _ b: Int, _ c: Int) -> UInt32 {
        ((a << b) & 0x8000_0000) >> c
    }

    private static func sboxBit(_ a: Int) -> Int {
        (a & 32) | ((a & 31) >> 1) | ((a & 1) << 4)
    }

    private static func initialPermutation(_ input: [UInt8]) -> (UInt32, UInt32) {
        var s0: UInt32 = 0
        var s1: UInt32 = 0
        for i in 0..<32 {
            s0 |= bitnum(input, ipTable0[i], 31 - i)
            s1 |= bitnum(input, ipTable1[i], 31 - i)
        }
        return (s0, s1)
    }

    private static func inversePermutation(_ s0: UInt32, _ s1: UInt32) -> [UInt8] {
        var data = [UInt8](repeating: 0, count: 8)
        for row in 0..<8 {
            let base = 7 - row
            let val =
                bitnumIntr(s1, base, 7) | bitnumIntr(s0, base, 6)
                | bitnumIntr(s1, base + 8, 5) | bitnumIntr(s0, base + 8, 4)
                | bitnumIntr(s1, base + 16, 3) | bitnumIntr(s0, base + 16, 2)
                | bitnumIntr(s1, base + 24, 1) | bitnumIntr(s0, base + 24, 0)
            data[invOrder[row]] = UInt8(truncatingIfNeeded: val)
        }
        return data
    }

    private static func feistel(_ state: UInt32, _ key: RoundKey) -> UInt32 {
        let t1 =
            bitnumIntl(state, 31, 0) | ((state & 0xF000_0000) >> 1) | bitnumIntl(state, 4, 5)
            | bitnumIntl(state, 3, 6) | ((state & 0x0F00_0000) >> 3) | bitnumIntl(state, 8, 11)
            | bitnumIntl(state, 7, 12) | ((state & 0x00F0_0000) >> 5) | bitnumIntl(state, 12, 17)
            | bitnumIntl(state, 11, 18) | ((state & 0x000F_0000) >> 7) | bitnumIntl(state, 16, 23)
        let t2 =
            bitnumIntl(state, 15, 0) | ((state & 0x0000_F000) << 15) | bitnumIntl(state, 20, 5)
            | bitnumIntl(state, 19, 6) | ((state & 0x0000_0F00) << 13) | bitnumIntl(state, 24, 11)
            | bitnumIntl(state, 23, 12) | ((state & 0x0000_00F0) << 11) | bitnumIntl(state, 28, 17)
            | bitnumIntl(state, 27, 18) | ((state & 0x0000_000F) << 9) | bitnumIntl(state, 0, 23)

        let l0 = Int((t1 >> 24) & 0xFF) ^ key.0
        let l1 = Int((t1 >> 16) & 0xFF) ^ key.1
        let l2 = Int((t1 >> 8) & 0xFF) ^ key.2
        let l3 = Int((t2 >> 24) & 0xFF) ^ key.3
        let l4 = Int((t2 >> 16) & 0xFF) ^ key.4
        let l5 = Int((t2 >> 8) & 0xFF) ^ key.5

        let s =
            (UInt32(sbox[0][sboxBit(l0 >> 2)]) << 28)
            | (UInt32(sbox[1][sboxBit(((l0 & 0x03) << 4) | (l1 >> 4))]) << 24)
            | (UInt32(sbox[2][sboxBit(((l1 & 0x0F) << 2) | (l2 >> 6))]) << 20)
            | (UInt32(sbox[3][sboxBit(l2 & 0x3F)]) << 16)
            | (UInt32(sbox[4][sboxBit(l3 >> 2)]) << 12)
            | (UInt32(sbox[5][sboxBit(((l3 & 0x03) << 4) | (l4 >> 4))]) << 8)
            | (UInt32(sbox[6][sboxBit(((l4 & 0x0F) << 2) | (l5 >> 6))]) << 4)
            | UInt32(sbox[7][sboxBit(l5 & 0x3F)])

        var out: UInt32 = 0
        for i in 0..<32 { out |= bitnumIntl(s, pBox[i], i) }
        return out
    }

    private static func keySchedule(_ key: [UInt8], decrypt: Bool) -> [RoundKey] {
        var schedule = Array(repeating: (0, 0, 0, 0, 0, 0), count: 16)
        var c: UInt32 = 0
        var d: UInt32 = 0
        for i in 0..<28 {
            c |= bitnum(key, keyPermC[i], 31 - i)
            d |= bitnum(key, keyPermD[i], 31 - i)
        }
        for i in 0..<16 {
            let shift = keyRndShift[i]
            c = ((c << shift) | (c >> (28 - shift))) & 0xFFFF_FFF0
            d = ((d << shift) | (d >> (28 - shift))) & 0xFFFF_FFF0
            var k = [0, 0, 0, 0, 0, 0]
            for j in 0..<24 {
                k[j / 8] |= Int(bitnumIntr(c, keyCompression[j], 7 - (j % 8)))
            }
            for j in 24..<48 {
                k[j / 8] |= Int(bitnumIntr(d, keyCompression[j] - 27, 7 - (j % 8)))
            }
            let idx = decrypt ? 15 - i : i
            schedule[idx] = (k[0], k[1], k[2], k[3], k[4], k[5])
        }
        return schedule
    }

    private static func cryptBlock(_ block: [UInt8], _ keys: [RoundKey]) -> [UInt8] {
        var (s0, s1) = initialPermutation(block)
        for idx in 0..<15 {
            let prev = s1
            s1 = feistel(s1, keys[idx]) ^ s0
            s0 = prev
        }
        s0 = feistel(s1, keys[15]) ^ s0
        return inversePermutation(s0, s1)
    }

    static func decrypt(_ data: Data, key: [UInt8] = qrcKey) -> Data? {
        guard key.count == 24, !data.isEmpty, data.count % 8 == 0 else { return nil }
        let schedules =
            key == qrcKey
            ? defaultDecryptSchedules
            : [
                keySchedule(Array(key[16..<24]), decrypt: true),
                keySchedule(Array(key[8..<16]), decrypt: false),
                keySchedule(Array(key[0..<8]), decrypt: true),
            ]
        let bytes = Array(data)
        var out = [UInt8]()
        out.reserveCapacity(bytes.count)
        for off in stride(from: 0, to: bytes.count, by: 8) {
            var block = Array(bytes[off..<(off + 8)])
            for sched in schedules { block = cryptBlock(block, sched) }
            out.append(contentsOf: block)
        }
        return Data(out)
    }

    static func encrypt(_ data: Data, key: [UInt8] = qrcKey) -> Data? {
        guard key.count == 24, !data.isEmpty, data.count % 8 == 0 else { return nil }
        let schedules =
            key == qrcKey
            ? defaultEncryptSchedules
            : [
                keySchedule(Array(key[0..<8]), decrypt: false),
                keySchedule(Array(key[8..<16]), decrypt: true),
                keySchedule(Array(key[16..<24]), decrypt: false),
            ]
        let bytes = Array(data)
        var out = [UInt8]()
        out.reserveCapacity(bytes.count)
        for off in stride(from: 0, to: bytes.count, by: 8) {
            var block = Array(bytes[off..<(off + 8)])
            for sched in schedules { block = cryptBlock(block, sched) }
            out.append(contentsOf: block)
        }
        return Data(out)
    }
}
