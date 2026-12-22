using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;

public static class IpaZip
{
    // 把中央目录里的「version made by」OS 改成 Unix，并写回原 IPA 的 Unix 权限位。
    // .NET 的 ZipArchive 重新打包后这两项都会丢，iOS 安装时权限不对会失败。
    public static int PatchCentral(string path, System.Collections.IDictionary attrs)
    {
        using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.ReadWrite))
        {
            long len = fs.Length;
            int tailLen = (int)Math.Min(len, 65557);
            byte[] tail = new byte[tailLen];
            fs.Seek(len - tailLen, SeekOrigin.Begin);
            fs.Read(tail, 0, tailLen);
            int eocd = -1;
            for (int i = tailLen - 22; i >= 0; i--)
            {
                if (tail[i] == 0x50 && tail[i + 1] == 0x4b && tail[i + 2] == 0x05 && tail[i + 3] == 0x06) { eocd = i; break; }
            }
            if (eocd < 0) return 0;
            long cdOffset = BitConverter.ToUInt32(tail, eocd + 16);
            int count = BitConverter.ToUInt16(tail, eocd + 10);
            if (count == 0xFFFF) return 0;
            fs.Seek(cdOffset, SeekOrigin.Begin);
            int patched = 0;
            for (int i = 0; i < count; i++)
            {
                long entryStart = fs.Position;
                byte[] h = new byte[46];
                if (fs.Read(h, 0, 46) != 46) break;
                if (BitConverter.ToUInt32(h, 0) != 0x02014b50) break;
                int nameLen = BitConverter.ToUInt16(h, 28);
                int extraLen = BitConverter.ToUInt16(h, 30);
                int commentLen = BitConverter.ToUInt16(h, 32);
                byte[] nb = new byte[nameLen];
                if (fs.Read(nb, 0, nameLen) != nameLen) break;
                string name = Encoding.UTF8.GetString(nb);
                h[5] = 3;
                uint attr;
                if (attrs == null || !attrs.Contains(name))
                    attr = name.EndsWith("/") ? 0x41ED0000u : 0x81A40000u;
                else
                    attr = Convert.ToUInt32(attrs[name]);
                byte[] ab = BitConverter.GetBytes(attr);
                Buffer.BlockCopy(ab, 0, h, 38, 4);
                fs.Seek(entryStart, SeekOrigin.Begin);
                fs.Write(h, 0, 46);
                fs.Seek(entryStart + 46 + nameLen + extraLen + commentLen, SeekOrigin.Begin);
                patched++;
            }
            return patched;
        }
    }
}

public static class IpaPlistTool
{
    static ulong ReadBE(byte[] b, int off, int size)
    {
        ulong v = 0;
        for (int i = 0; i < size; i++) v = (v << 8) | b[off + i];
        return v;
    }

    static void WriteBE(byte[] b, int off, int size, ulong v)
    {
        for (int i = size - 1; i >= 0; i--) { b[off + i] = (byte)(v & 0xFF); v >>= 8; }
    }

    class Obj
    {
        public int Offset;
        public int Type;
        public int Size;
        public int DataOffset;
        public ulong IntVal;
        public int[] Refs;
        public int RefsOffset;
        public int Count;
    }

    static Obj ReadObj(byte[] b, int offsetSize, int refSize, ulong off)
    {
        int o = (int)off;
        byte marker = b[o];
        Obj obj = new Obj();
        obj.Offset = o;
        obj.DataOffset = o + 1;
        obj.Type = marker >> 4;
        int low = marker & 0xF;
        obj.Size = low;
        if (obj.Type == 0x1)
        {
            int bytes = 1 << low;
            obj.Size = bytes;
            obj.IntVal = ReadBE(b, o + 1, bytes);
        }
        else if (obj.Type == 0x5 || obj.Type == 0x6)
        {
            int p = o + 1;
            int len = low;
            if (low == 0xF)
            {
                int isz = 1 << (b[p] & 0xF);
                len = (int)ReadBE(b, p + 1, isz);
                p += 1 + isz;
            }
            obj.Size = len;
            obj.DataOffset = p;
        }
        else if (obj.Type == 0xA || obj.Type == 0xD)
        {
            int count = low;
            int p = o + 1;
            if (low == 0xF)
            {
                int isz = 1 << (b[p] & 0xF);
                count = (int)ReadBE(b, p + 1, isz);
                p += 1 + isz;
            }
            obj.Count = count;
            obj.RefsOffset = p;
            int n = (obj.Type == 0xA) ? count : count * 2;
            obj.Refs = new int[n];
            for (int i = 0; i < n; i++) obj.Refs[i] = (int)ReadBE(b, p + i * refSize, refSize);
        }
        return obj;
    }

    static string ReadStr(byte[] b, Obj o)
    {
        if (o.Type == 0x5) return Encoding.ASCII.GetString(b, o.DataOffset, o.Size);
        if (o.Type == 0x6) return Encoding.BigEndianUnicode.GetString(b, o.DataOffset, o.Size * 2);
        return "";
    }

    public static bool IsBinary(byte[] data)
    {
        if (data == null || data.Length < 40) return false;
        return data[0] == (byte)'b' && data[1] == (byte)'p' && data[2] == (byte)'l' && data[3] == (byte)'i'
            && data[4] == (byte)'s' && data[5] == (byte)'t';
    }

    static ulong[] GetOffsets(byte[] data, out int offsetSize, out int refSize, out int topObject)
    {
        int trailer = data.Length - 32;
        offsetSize = data[trailer + 6];
        refSize = data[trailer + 7];
        ulong numObjects = ReadBE(data, trailer + 8, 8);
        topObject = (int)ReadBE(data, trailer + 16, 8);
        ulong offsetTableOffset = ReadBE(data, trailer + 24, 8);
        ulong[] offsets = new ulong[numObjects];
        for (ulong i = 0; i < numObjects; i++)
            offsets[i] = ReadBE(data, (int)offsetTableOffset + (int)i * offsetSize, offsetSize);
        return offsets;
    }

    // 把 softwareVersionExternalIdentifier 改成 softwareVersionExternalIdentifiers 数组的第一个（最旧）值
    public static byte[] MakeFakeOld(byte[] data, out string info)
    {
        info = "";
        if (!IsBinary(data)) throw new Exception("不是二进制 plist");
        int offsetSize, refSize, topObject;
        ulong[] offsets = GetOffsets(data, out offsetSize, out refSize, out topObject);

        Obj top = ReadObj(data, offsetSize, refSize, offsets[topObject]);
        if (top.Type != 0xD) throw new Exception("顶层对象不是字典");
        int curRef = -1, arrRef = -1, curKeyIndex = -1;
        for (int i = 0; i < top.Count; i++)
        {
            int keyRef = top.Refs[i];
            int valRef = top.Refs[top.Count + i];
            Obj k = ReadObj(data, offsetSize, refSize, offsets[keyRef]);
            if (k.Type != 0x5 && k.Type != 0x6) continue;
            string key = ReadStr(data, k);
            if (key == "softwareVersionExternalIdentifier") { curRef = valRef; curKeyIndex = i; }
            else if (key == "softwareVersionExternalIdentifiers") arrRef = valRef;
        }
        if (curRef < 0 || arrRef < 0) throw new Exception("找不到 softwareVersionExternalIdentifier(s)");
        Obj cur = ReadObj(data, offsetSize, refSize, offsets[curRef]);
        Obj arr = ReadObj(data, offsetSize, refSize, offsets[arrRef]);
        if (cur.Type != 0x1 || arr.Type != 0xA || arr.Count == 0) throw new Exception("字段类型不符合预期");
        Obj first = ReadObj(data, offsetSize, refSize, offsets[arr.Refs[0]]);
        if (first.Type != 0x1) throw new Exception("数组首项不是整数");
        ulong oldVal = cur.IntVal;
        ulong newVal = first.IntVal;
        // 不能直接改这个整数的字节：二进制 plist 里相同的值会共用同一个对象，
        // 直接改会把数组里对应那一项也改掉。这里改为把字典的值引用指向数组首项对象。
        int valueRefOffset = top.RefsOffset + (top.Count + curKeyIndex) * refSize;
        WriteBE(data, valueRefOffset, refSize, (ulong)arr.Refs[0]);
        info = "softwareVersionExternalIdentifier " + oldVal + " -> " + newVal;
        return data;
    }

    // ---------------------------------------------------------------- 通用解析（账号信息清理用）

    static int ReadLen(byte[] b, ref int p, int low)
    {
        if (low != 0xF) return low;
        int isz = 1 << (b[p] & 0xF);
        int len = (int)ReadBE(b, p + 1, isz);
        p += 1 + isz;
        return len;
    }

    static object ParseVal(byte[] b, int refSize, ulong[] offsets, int idx, int depth)
    {
        if (depth > 64) throw new Exception("plist 嵌套过深");
        int o = (int)offsets[idx];
        byte marker = b[o];
        int type = marker >> 4, low = marker & 0xF;
        int p = o + 1;
        switch (type)
        {
            case 0x0:
                if (low == 0x8) return false;
                if (low == 0x9) return true;
                return null;
            case 0x1:
                return (object)ReadBE(b, p, 1 << low);
            case 0x2:
            {
                int bytes = 1 << low;
                byte[] tmp = new byte[bytes];
                Array.Copy(b, p, tmp, 0, bytes);
                Array.Reverse(tmp);
                if (bytes == 4) return (double)BitConverter.ToSingle(tmp, 0);
                return BitConverter.ToDouble(tmp, 0);
            }
            case 0x3:
            {
                byte[] tmp = new byte[8];
                Array.Copy(b, p, tmp, 0, 8);
                Array.Reverse(tmp);
                double secs = BitConverter.ToDouble(tmp, 0);
                return new DateTime(2001, 1, 1, 0, 0, 0, DateTimeKind.Utc).AddSeconds(secs);
            }
            case 0x4:
            {
                int len = ReadLen(b, ref p, low);
                byte[] data = new byte[len];
                Array.Copy(b, p, data, 0, len);
                return data;
            }
            case 0x5:
            case 0x6:
            case 0x7:
            {
                int len = ReadLen(b, ref p, low);
                if (type == 0x5) return Encoding.ASCII.GetString(b, p, len);
                if (type == 0x6) return Encoding.BigEndianUnicode.GetString(b, p, len * 2);
                return Encoding.UTF8.GetString(b, p, len);
            }
            case 0x8:
                return (object)ReadBE(b, p, low + 1);
            case 0xA:
            case 0xC:
            {
                int count = ReadLen(b, ref p, low);
                List<object> list = new List<object>();
                for (int i = 0; i < count; i++)
                    list.Add(ParseVal(b, refSize, offsets, (int)ReadBE(b, p + i * refSize, refSize), depth + 1));
                return list;
            }
            case 0xD:
            {
                int count = ReadLen(b, ref p, low);
                List<KeyValuePair<string, object>> dict = new List<KeyValuePair<string, object>>();
                for (int i = 0; i < count; i++)
                {
                    int kref = (int)ReadBE(b, p + i * refSize, refSize);
                    int vref = (int)ReadBE(b, p + (count + i) * refSize, refSize);
                    object k = ParseVal(b, refSize, offsets, kref, depth + 1);
                    object v = ParseVal(b, refSize, offsets, vref, depth + 1);
                    dict.Add(new KeyValuePair<string, object>(Convert.ToString(k), v));
                }
                return dict;
            }
        }
        return null;
    }

    static void Esc(StringBuilder sb, string s)
    {
        sb.Append(s.Replace("&", "&amp;").Replace("<", "&lt;").Replace(">", "&gt;"));
    }

    static void EmitVal(StringBuilder sb, object v, int indent)
    {
        string pad = new string('\t', indent);
        if (v == null) { sb.Append(pad).AppendLine("<string></string>"); return; }
        if (v is bool) { sb.Append(pad).AppendLine((bool)v ? "<true/>" : "<false/>"); return; }
        if (v is string) { sb.Append(pad).Append("<string>"); Esc(sb, (string)v); sb.AppendLine("</string>"); return; }
        if (v is ulong) { sb.Append(pad).Append("<integer>").Append(((ulong)v).ToString(CultureInfo.InvariantCulture)).AppendLine("</integer>"); return; }
        if (v is double) { sb.Append(pad).Append("<real>").Append(((double)v).ToString("R", CultureInfo.InvariantCulture)).AppendLine("</real>"); return; }
        if (v is DateTime) { sb.Append(pad).Append("<date>").Append(((DateTime)v).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ", CultureInfo.InvariantCulture)).AppendLine("</date>"); return; }
        if (v is byte[]) { sb.Append(pad).Append("<data>").Append(Convert.ToBase64String((byte[])v)).AppendLine("</data>"); return; }
        List<object> arr = v as List<object>;
        if (arr != null)
        {
            sb.Append(pad).AppendLine("<array>");
            foreach (object x in arr) EmitVal(sb, x, indent + 1);
            sb.Append(pad).AppendLine("</array>");
            return;
        }
        List<KeyValuePair<string, object>> dict = v as List<KeyValuePair<string, object>>;
        if (dict != null)
        {
            sb.Append(pad).AppendLine("<dict>");
            foreach (KeyValuePair<string, object> kv in dict)
            {
                sb.Append(pad).Append("\t<key>"); Esc(sb, kv.Key); sb.AppendLine("</key>");
                EmitVal(sb, kv.Value, indent + 1);
            }
            sb.Append(pad).AppendLine("</dict>");
            return;
        }
        sb.Append(pad).AppendLine("<string></string>");
    }

    // 清掉 iTunesMetadata.plist 里的账号字段，返回 XML 格式的 plist 字节
    public static byte[] StripAccountInfo(byte[] data, out string info)
    {
        info = "";
        if (!IsBinary(data)) throw new Exception("不是二进制 plist");
        int offsetSize, refSize, topObject;
        ulong[] offsets = GetOffsets(data, out offsetSize, out refSize, out topObject);
        object root = ParseVal(data, refSize, offsets, topObject, 0);
        List<KeyValuePair<string, object>> dict = root as List<KeyValuePair<string, object>>;
        if (dict == null) throw new Exception("顶层对象不是字典");
        int removed = 0;
        for (int i = dict.Count - 1; i >= 0; i--)
        {
            string k = dict[i].Key;
            if (string.Equals(k, "appleId", StringComparison.OrdinalIgnoreCase) ||
                string.Equals(k, "apple-id", StringComparison.OrdinalIgnoreCase) ||
                string.Equals(k, "userName", StringComparison.OrdinalIgnoreCase))
            {
                dict.RemoveAt(i); removed++; continue;
            }
            if (k == "com.apple.iTunesStore.downloadInfo")
            {
                List<KeyValuePair<string, object>> sub = dict[i].Value as List<KeyValuePair<string, object>>;
                if (sub != null)
                {
                    for (int j = sub.Count - 1; j >= 0; j--)
                        if (sub[j].Key == "accountInfo") { sub.RemoveAt(j); removed++; }
                }
            }
        }
        StringBuilder sb = new StringBuilder();
        sb.AppendLine("<?xml version=\"1.0\" encoding=\"UTF-8\"?>");
        sb.AppendLine("<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">");
        sb.AppendLine("<plist version=\"1.0\">");
        EmitVal(sb, dict, 0);
        sb.AppendLine("</plist>");
        info = "移除账号字段 " + removed + " 个";
        return Encoding.UTF8.GetBytes(sb.ToString());
    }
}
