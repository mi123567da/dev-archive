using System;
using System.IO;

// WPF 能读到首像素并不代表收到了整张图。保存前直接校验传入的原始字节。
internal static class RasterCheck
{
    private static InvalidDataException Invalid()
    {
        return new InvalidDataException("图片数据损坏、不完整或不受支持。");
    }

    internal static void Validate(byte[] raw)
    {
        if (raw == null || raw.Length < 8) throw Invalid();
        if (raw[0] == 0xff && raw[1] == 0xd8)
        {
            Jpeg(raw);
            return;
        }
        if (U32(raw, 0) != 0x89504e47u || U32(raw, 4) != 0x0d0a1a0au) throw Invalid();
        Png(raw);
    }

    private static int U16(byte[] data, int p)
    {
        return (data[p] << 8) | data[p + 1];
    }

    private static uint U32(byte[] data, int p)
    {
        return ((uint)data[p] << 24) | ((uint)data[p + 1] << 16) | ((uint)data[p + 2] << 8) | data[p + 3];
    }

    private static void Dimensions(uint width, uint height)
    {
        // 与原图解码的上限保持一致，也限制单独调用时的计算量和行缓冲大小。
        if (width == 0 || height == 0 || width > 8192 || height > 8192 || width * height > 32000000)
            throw Invalid();
    }

    private const uint IHDR = 0x49484452u, PLTE = 0x504c5445u, IDAT = 0x49444154u;
    private const uint IEND = 0x49454e44u, TRNS = 0x74524e53u;
    private static readonly uint[] CrcTable = MakeCrcTable();

    private static uint[] MakeCrcTable()
    {
        uint[] table = new uint[256];
        for (uint i = 0; i < 256; ++i)
        {
            uint c = i;
            for (int n = 0; n < 8; ++n)
                c = (c >> 1) ^ ((c & 1) == 0 ? 0u : 0xedb88320u);
            table[i] = c;
        }
        return table;
    }

    private static void CheckChunk(byte[] raw, int start, int end)
    {
        uint crc = 0xffffffffu;
        for (int p = start; p < start + 4; ++p)
        {
            int c = raw[p];
            if (!(c >= 'A' && c <= 'Z' || c >= 'a' && c <= 'z')) throw Invalid();
        }
        if ((raw[start + 2] & 32) != 0) throw Invalid();
        for (int i = start; i < end; ++i)
            crc = CrcTable[(crc ^ raw[i]) & 255] ^ (crc >> 8);
        if (~crc != U32(raw, end)) throw Invalid();
    }

    private static int Channels(int color, int depth)
    {
        bool full = depth == 8 || depth == 16;
        bool packed = depth == 1 || depth == 2 || depth == 4;
        if (color == 0 && (full || packed)) return 1;
        if (color == 2 && full) return 3;
        if (color == 3 && (packed || depth == 8)) return 1;
        if (color == 4 && full) return 2;
        if (color == 6 && full) return 4;
        throw Invalid();
    }

    private static void Png(byte[] raw)
    {
        int width = 0, height = 0, depth = 0, color = 0, bits = 0;
        int first = -1, compressed = 0, palette = 0;
        bool interlaced = false, transparent = false, afterData = false;
        for (int p = 8; p <= raw.Length - 12; )
        {
            uint length = U32(raw, p);
            if (length > raw.Length - p - 12) throw Invalid();
            int size = (int)length, data = p + 8, end = data + size;
            uint type = U32(raw, p + 4);
            CheckChunk(raw, p + 4, end);
            if (p == 8 && type != IHDR) throw Invalid();
            if (first >= 0 && type != IDAT) afterData = true;
            switch (type)
            {
                case IHDR:
                    if (p != 8 || size != 13 || raw[data + 10] != 0 || raw[data + 11] != 0 ||
                        raw[data + 12] > 1) throw Invalid();
                    Dimensions(U32(raw, data), U32(raw, data + 4));
                    width = (int)U32(raw, data);
                    height = (int)U32(raw, data + 4);
                    depth = raw[data + 8];
                    color = raw[data + 9];
                    bits = Channels(color, depth) * depth;
                    interlaced = raw[data + 12] != 0;
                    break;
                case PLTE:
                    if (palette != 0 || first >= 0 || transparent || color == 0 || color == 4 ||
                        size == 0 || size > 768 || size % 3 != 0) throw Invalid();
                    palette = size / 3;
                    if (color == 3 && palette > (1 << depth)) throw Invalid();
                    break;
                case TRNS:
                    if (transparent || first >= 0) throw Invalid();
                    transparent = true;
                    if (color == 3)
                    {
                        if (size == 0 || size > palette) throw Invalid();
                    }
                    else
                    {
                        if (!(color == 0 && size == 2 || color == 2 && size == 6)) throw Invalid();
                        for (int i = data; i < end; i += 2) if (U16(raw, i) >= (1 << depth)) throw Invalid();
                    }
                    break;
                case IDAT:
                    if (afterData || color == 3 && palette == 0) throw Invalid();
                    if (first < 0) first = p;
                    compressed += size;
                    break;
                case IEND:
                    if (size != 0 || end + 4 != raw.Length || compressed < 8) throw Invalid();
                    Pixels(new ImageData(raw, first, compressed), width, height, bits, interlaced,
                        color == 3 ? palette : 0);
                    return;
                default:
                    // 保留附加块，包括颜色配置和来源信息。未知关键块无法安全解释。
                    if ((raw[p + 4] & 32) == 0) throw Invalid();
                    break;
            }
            p = end + 4;
        }
        throw Invalid();
    }

    // DEFLATE 规范码按码长分组，同长度的符号按原顺序排列。固定表只读，
    // 动态表按图复用，避免分块数量决定内存用量。
    private sealed class Codes
    {
        internal readonly int[] Counts = new int[16], Symbols;
        private readonly int[] next = new int[16];
        internal int Max;

        internal Codes(int capacity) { Symbols = new int[capacity]; }

        internal void Build(byte[] lengths, int start, int n, bool allowSingle, bool allowEmpty)
        {
            Array.Clear(Counts, 0, Counts.Length);
            Max = 0;
            for (int i = 0; i < n; ++i)
            {
                int bits = lengths[start + i];
                if (bits == 0) continue;
                ++Counts[bits];
                if (bits > Max) Max = bits;
            }
            if (Max == 0)
            {
                if (!allowEmpty) throw Invalid();
                return;
            }
            int free = 1, index = 0;
            for (int bits = 1; bits <= Max; ++bits)
            {
                free = free * 2 - Counts[bits];
                if (free < 0) throw Invalid();
                next[bits] = index;
                index += Counts[bits];
            }
            if (free != 0 && !(allowSingle && Max == 1)) throw Invalid();
            for (int i = 0; i < n; ++i)
            {
                int bits = lengths[start + i];
                if (bits != 0) Symbols[next[bits]++] = i;
            }
        }

        internal static Codes Fixed(bool distance)
        {
            byte[] lengths = new byte[distance ? 32 : 288];
            for (int i = 0; i < lengths.Length; ++i)
                lengths[i] = (byte)(distance ? 5 : i < 144 ? 8 : i < 256 ? 9 : i < 280 ? 7 : 8);
            var codes = new Codes(lengths.Length);
            codes.Build(lengths, 0, lengths.Length, false, false);
            return codes;
        }
    }

    // 框架的 DeflateStream 可把截断当成普通 EOF，也可能用零填充尚不存在的历史。
    // 这里按需读取已校验的连续 IDAT，精确检查终块、窗口和每次反向引用的边界。
    private sealed class ImageData
    {
        private static readonly Codes FixedLiterals = Codes.Fixed(false), FixedDistances = Codes.Fixed(true);
        private static readonly int[] Order = {16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15};
        private static readonly int[] Lengths = {
            3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258
        };
        private readonly Codes meta = new Codes(19), literals = new Codes(286), distances = new Codes(32);
        private readonly byte[] raw, window, lengths = new byte[286 + 32];
        private Codes lit, dist;
        private int pos, end, remaining, available;
        private uint bits;
        private bool last, needBlock = true;
        private int emitted, repeat, distance;

        internal ImageData(byte[] source, int first, int size)
        {
            raw = source;
            pos = first + 8;
            end = pos + (int)U32(raw, first);
            int cmf = Next(), flg = Next();
            if ((cmf & 15) != 8 || (cmf >> 4) > 7 || ((cmf << 8) + flg) % 31 != 0 || (flg & 32) != 0)
                throw Invalid();
            window = new byte[1 << ((cmf >> 4) + 8)];
            remaining = size - 6;
        }

        private int Next()
        {
            while (pos == end)
            {
                // 当前数据末尾跳过 CRC，下一块也可能是零长 IDAT。
                int chunk = end + 4;
                pos = chunk + 8;
                end = pos + (int)U32(raw, chunk);
            }
            return raw[pos++];
        }

        private void Fill(int count)
        {
            while (available < count && remaining > 0)
            {
                bits |= (uint)Next() << available;
                available += 8;
                --remaining;
            }
        }

        private int Take(int count)
        {
            if (available < count) Fill(count);
            if (available < count) throw Invalid();
            int value = (int)(bits & ((1u << count) - 1));
            bits >>= count;
            available -= count;
            return value;
        }

        private int Symbol(Codes table)
        {
            if (available < table.Max) Fill(table.Max);
            int limit = Math.Min(table.Max, available);
            int code = 0, start = 0;
            uint source = bits;
            // Huffman 码先读高位。每次排除这一长度的整组短码，再延长前缀。
            for (int k = 1; k <= limit; ++k)
            {
                code = code * 2 + (int)(source & 1);
                source >>= 1;
                int n = table.Counts[k];
                if (code < n)
                {
                    bits = source;
                    available -= k;
                    return table.Symbols[start + code];
                }
                code -= n;
                start += n;
            }
            throw Invalid();
        }

        private void DynamicTables()
        {
            int nl = Take(5) + 257, nd = Take(5) + 1, nc = Take(4) + 4;
            if (nl > 286 || nd > 30) throw Invalid();
            Array.Clear(lengths, 0, 19);
            for (int i = 0; i < nc; ++i) lengths[Order[i]] = (byte)Take(3);
            meta.Build(lengths, 0, 19, false, false);
            for (int i = 0; i < nl + nd; )
            {
                int value = Symbol(meta);
                if (value <= 15) { lengths[i++] = (byte)value; continue; }
                if (value == 16 && i == 0) throw Invalid();
                byte length = value == 16 ? lengths[i - 1] : (byte)0;
                int n = value == 16 ? Take(2) + 3 : value == 17 ? Take(3) + 3 : Take(7) + 11;
                if (n > nl + nd - i) throw Invalid();
                while (n-- > 0) lengths[i++] = length;
            }
            if (lengths[256] == 0) throw Invalid();
            literals.Build(lengths, 0, nl, true, false);
            distances.Build(lengths, nl, nd, true, true);
            lit = literals;
            dist = distances;
        }

        private int Decode()
        {
            while (repeat == 0)
            {
                if (needBlock)
                {
                    if (last) return -1;
                    last = Take(1) != 0;
                    int type = Take(2);
                    if (type == 0)
                    {
                        // 原样块的长度与反码从下一字节开始，允许长度为零。
                        Take(available & 7);
                        repeat = Take(16);
                        if ((repeat ^ Take(16)) != 65535) throw Invalid();
                        distance = 0;
                        continue;
                    }
                    if (type == 1) { lit = FixedLiterals; dist = FixedDistances; }
                    else if (type == 2) DynamicTables();
                    else throw Invalid();
                    needBlock = false;
                }
                int s = Symbol(lit);
                if (s < 256) return s;
                if (s == 256) { needBlock = true; continue; }
                if (s > 285) throw Invalid();
                repeat = Lengths[s - 257];
                if (s >= 265 && s <= 284) repeat += Take((s - 261) / 4);
                int d = Symbol(dist);
                if (d >= 30) throw Invalid();
                if (d < 4) distance = d + 1;
                else
                {
                    int extra = d / 2 - 1;
                    distance = ((2 + (d & 1)) << extra) + 1 + Take(extra);
                }
                if (distance > window.Length || distance > emitted) throw Invalid();
            }
            --repeat;
            // 逐字节回读，允许复制区与刚写入的历史重叠。
            return distance == 0 ? Take(8) : window[(emitted - distance) & (window.Length - 1)];
        }

        internal void ReadRow(byte[] row, int bytes)
        {
            for (int i = 0; i < bytes; ++i)
            {
                int value = Decode();
                if (value < 0) throw Invalid();
                row[i] = window[emitted++ & (window.Length - 1)] = (byte)value;
            }
        }

        internal void Finish(uint adler)
        {
            // 只能剩终块所在字节的填充位。多出一个像素字节或一条压缩流都拒绝。
            if (Decode() != -1 || remaining != 0 || available >= 8) throw Invalid();
            uint stored = ((uint)Next() << 24) | ((uint)Next() << 16) | ((uint)Next() << 8) | (uint)Next();
            if (adler != stored) throw Invalid();
        }
    }

    // 每个子图的起点和步长。最后一项用于无交错图。
    private static readonly int[,] Passes = {
        {0,0,8,8}, {4,0,8,8}, {0,4,4,8}, {2,0,4,4},
        {0,2,2,4}, {1,0,2,2}, {0,1,1,2}, {0,0,1,1}
    };

    private static void Pixels(ImageData input, int width, int height, int bits, bool interlaced, int palette)
    {
        // 最大一行 65537 字节。只有调色板条目未填满时才需要按行还原索引。
        byte[] row = new byte[1 + (width * bits + 7) / 8];
        byte[] previous = palette > 0 && palette < (1 << bits) ? new byte[row.Length] : null;
        ulong a = 1, b = 0;
        for (int pass = interlaced ? 0 : 7; pass < (interlaced ? 7 : 8); ++pass)
        {
            int dx = Passes[pass, 2], dy = Passes[pass, 3];
            int w = (width - Passes[pass, 0] + dx - 1) / dx;
            int h = (height - Passes[pass, 1] + dy - 1) / dy;
            if (w == 0 || h == 0) continue;
            int bytes = 1 + (w * bits + 7) / 8;
            if (previous != null) Array.Clear(previous, 0, bytes);
            for (int y = 0; y < h; ++y)
            {
                input.ReadRow(row, bytes);
                if (row[0] > 4) throw Invalid();
                for (int i = 0; i < bytes; ++i)
                {
                    a += row[i];
                    b += a;
                }
                a %= 65521;
                b %= 65521;
                if (previous != null) CheckIndices(row, previous, w, bits, palette);
            }
        }
        input.Finish((uint)((b << 16) | a));
    }

    private static void CheckIndices(byte[] row, byte[] previous, int width, int depth, int palette)
    {
        int mask = (1 << depth) - 1, left = 0, corner = 0;
        for (int i = 1, x = 0; x < width; ++i)
        {
            int above = previous[i], value = row[i];
            switch (row[0])
            {
                case 1: value += left; break;
                case 2: value += above; break;
                case 3: value += (left + above) >> 1; break;
                case 4:
                    int l = Math.Abs(above - corner), u = Math.Abs(left - corner);
                    int c = Math.Abs(left + above - 2 * corner);
                    value += l <= u && l <= c ? left : u <= c ? above : corner;
                    break;
            }
            corner = above;
            previous[i] = (byte)(value & 255);
            left = previous[i];
            for (int shift = 8 - depth; shift >= 0 && x < width; shift -= depth, ++x)
                if (((left >> shift) & mask) >= palette) throw Invalid();
        }
    }

    // JPEG 只检查容器和明显截断。跳过段内的缩略图，识别熵编码中的填充、
    // 转义和重启标记，允许渐进式 JPEG 的多个扫描段。
    private static void Jpeg(byte[] raw)
    {
        int p = 2;
        bool frame = false, scanned = false, entropy = false, hasData = false;
        while (p < raw.Length)
        {
            if (raw[p++] != 0xff)
            {
                if (!entropy) throw Invalid();
                hasData = true;
                continue;
            }
            while (p < raw.Length && raw[p] == 0xff) ++p;
            if (p == raw.Length) throw Invalid();
            int marker = raw[p++];
            if (entropy)
            {
                if (marker == 0) { hasData = true; continue; }
                if (marker >= 0xd0 && marker <= 0xd7) continue;
                if (!hasData) throw Invalid();
                entropy = false;
            }
            if (marker == 0xd9)
            {
                if (!scanned) throw Invalid();
                return;
            }
            if (marker == 1) continue;
            if (marker < 0xc0 || marker >= 0xd0 && marker <= 0xd8 || p > raw.Length - 2) throw Invalid();
            int size = U16(raw, p);
            if (size < 2 || size > raw.Length - p) throw Invalid();
            if (marker <= 0xcf && marker != 0xc4 && marker != 0xc8 && marker != 0xcc)
            {
                if (size < 11 || size != 8 + 3 * raw[p + 7]) throw Invalid();
                Dimensions((uint)U16(raw, p + 5), (uint)U16(raw, p + 3));
                frame = true;
            }
            else if (marker == 0xda)
            {
                if (!frame || size < 8 || size != 6 + 2 * raw[p + 2]) throw Invalid();
                scanned = entropy = true;
                hasData = false;
            }
            p += size;
        }
        throw Invalid();
    }
}
