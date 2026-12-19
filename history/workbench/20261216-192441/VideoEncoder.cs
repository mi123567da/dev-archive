using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Microsoft.Win32.SafeHandles;

// In-process only. Call on a dedicated MTA thread, before starting the GUI.
internal static class VideoEncoder
{
    const int Fps = 24;
    const int MaxFrames = 3600 * Fps;
    const int MaxImageBytes = 64 * 1024 * 1024;
    static readonly Regex DeviceName = new Regex(
        @"^(?:CON|CONIN\$|CONOUT\$|PRN|AUX|NUL|(?:COM|LPT)[0-9\u00B9\u00B2\u00B3]) *(?:\.|$)",
        RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);

    internal static int Run(string[] args)
    {
        string stage = "arguments";
        try
        {
            if (args == null || args.Length != 4 || args[0] != "--encode-video" || args[3] != "24")
                throw new ArgumentException("Expected --encode-video <frames directory> <new .mp4> 24");
            string input = LocalPath(args[1], true);
            string target = LocalPath(args[2], false);
            if (!String.Equals(Path.GetExtension(target), ".mp4", StringComparison.OrdinalIgnoreCase))
                throw new ArgumentException("Expected an .mp4 destination.");
            string partial = target + ".partial";

            stage = "paths";
            using (var directories = new DirectoryHandles())
            {
                directories.Pin(input);
                directories.Pin(Path.GetDirectoryName(target));
                RequireAbsent(target);
                RequireAbsent(partial);
                stage = "enumerating frames";
                List<string> frames = ListFrames(Directory.EnumerateFiles(input));

                stage = "COM initialization";
                int apartment = Thread.CurrentThread.GetApartmentState() == ApartmentState.STA ? 2 : 0;
                Marshal.ThrowExceptionForHR(CoInitializeEx(IntPtr.Zero, apartment));
                try
                {
                    var image = new Frame();
                    stage = Path.GetFileName(frames[0]);
                    image.Read(frames[0]);
                    stage = "creating partial file";
                    using (SafeFileHandle handle = Open(partial, 0xC0010000, 0, 1, 0)) // read/write/delete, CREATE_NEW
                    {
                        // Mark only this open file for cleanup, including on process termination.
                        DeleteOnClose(handle, true);
                        using (var file = new FileStream(handle, FileAccess.ReadWrite))
                        {
                            stage = "Media Foundation startup";
                            Marshal.ThrowExceptionForHR(MFStartup(0x00020070, 1)); // MFSTARTUP_NOSOCKET
                            try
                            {
                                Encode(file, frames, image, ref stage);
                            }
                            finally
                            {
                                Marshal.ThrowExceptionForHR(MFShutdown());
                            }
                            stage = "verifying MP4";
                            file.Flush(true);
                            VerifyMovie(file, image.Width, image.Height, frames.Count);
                            stage = "publishing MP4";
                            Publish(handle, target);
                        }
                    }
                }
                finally { CoUninitialize(); }
            }
            return 0;
        }
        catch (Exception ex)
        {
            try
            {
                Console.Error.WriteLine("VideoEncoder ({0}, 0x{1:X8}): {2}",
                    stage, ex.HResult, ex.Message);
            }
            catch { } // A WinExe may have no stderr.
            return 1;
        }
    }

    static string LocalPath(string path, bool directory)
    {
        if (String.IsNullOrEmpty(path)) throw new ArgumentException("Missing path.");
        path = path.Replace('/', '\\');
        if (path.Length < 3 || path[1] != ':' || path[2] != '\\' || path.IndexOf(':', 2) >= 0)
            throw new ArgumentException("Use absolute local drive paths.");
        if (directory && path.Length > 3) path = path.TrimEnd('\\');
        string full = Path.GetFullPath(path);
        if (!String.Equals(path, full, StringComparison.OrdinalIgnoreCase) || full.Length < 3)
            throw new ArgumentException("Use canonical paths without dot segments or trailing spaces.");
        foreach (string component in full.Substring(3).Split('\\'))
            if (DeviceName.IsMatch(component) || component.EndsWith(".", StringComparison.Ordinal) ||
                component.EndsWith(" ", StringComparison.Ordinal))
                throw new ArgumentException("Invalid or reserved path component.");
        DriveType type = new DriveInfo(full.Substring(0, 3)).DriveType;
        if (type != DriveType.Fixed && type != DriveType.Removable && type != DriveType.Ram)
            throw new ArgumentException("A local disk is required.");
        return full;
    }

    static List<string> ListFrames(IEnumerable<string> names)
    {
        var files = new List<string>();
        foreach (string name in names)
        {
            string ext = Path.GetExtension(name);
            if (!String.Equals(ext, ".png", StringComparison.OrdinalIgnoreCase) &&
                !String.Equals(ext, ".jpg", StringComparison.OrdinalIgnoreCase) &&
                !String.Equals(ext, ".jpeg", StringComparison.OrdinalIgnoreCase)) continue;
            if (DeviceName.IsMatch(Path.GetFileName(name))) throw new InvalidDataException("Reserved frame name.");
            if (files.Count >= MaxFrames) throw new InvalidDataException("More than " + MaxFrames + " frames.");
            files.Add(name);
        }
        if (files.Count == 0) throw new InvalidDataException("No PNG/JPEG frames.");
        // Every path has the same directory prefix.
        files.Sort(StringComparer.Ordinal);
        return files;
    }

    sealed class Frame
    {
        public int Width, Height;
        public byte[] Nv12;
        byte[] pixels;

        public void Read(string path)
        {
            using (SafeFileHandle handle = Open(path, 0x80000000, 1, 3, 0)) // read, OPEN_EXISTING
            using (var input = new FileStream(handle, FileAccess.Read))
            {
                CheckKind(handle, false);
                bool png = String.Equals(Path.GetExtension(path), ".png", StringComparison.OrdinalIgnoreCase);
                CheckImage(input, png);
                const BitmapCreateOptions options = BitmapCreateOptions.IgnoreColorProfile;
                BitmapDecoder decoder;
                if (png)
                    decoder = new PngBitmapDecoder(input, options, BitmapCacheOption.None);
                else
                    decoder = new JpegBitmapDecoder(input, options, BitmapCacheOption.None);
                BitmapSource source = decoder.Frames[0];
                int w = source.PixelWidth, h = source.PixelHeight;
                if (w < 16 || h < 16 || w > 4096 || h > 4096 || (w | h) % 2 != 0 || w * h > 4096 * 2160)
                    throw new InvalidDataException("Expected even dimensions of 16..4096 with at most 4096x2160 pixels.");
                if (pixels == null)
                {
                    Width = w;
                    Height = h;
                    pixels = new byte[w * h * 4];
                    Nv12 = new byte[w * h * 3 / 2];
                }
                if (w != Width || h != Height)
                    throw new InvalidDataException("Mixed frame sizes. Expected " + Width + "x" + Height +
                        ", got " + w + "x" + h + ".");
                // Premultiplied BGRA composites transparent pixels over black.
                if (source.Format != PixelFormats.Pbgra32 && source.Format != PixelFormats.Bgr32)
                    source = new FormatConvertedBitmap(source, PixelFormats.Pbgra32, null, 0);
                source.CopyPixels(pixels, Width * 4, 0);
            }
            ConvertToNv12();
        }

        // WIC can successfully return black/grey scanlines for a truncated image.
        // Require the format signature and the complete IEND or EOI before decoding.
        static void CheckImage(Stream input, bool png)
        {
            if (input.Length < (png ? 45 : 4) || input.Length > MaxImageBytes)
                throw new InvalidDataException("Incomplete image or file over 64 MiB.");
            bool valid;
            if (png)
            {
                valid = Read32(input) == 0x89504E47 && Read32(input) == 0x0D0A1A0A;
                input.Position = input.Length - 12;
                valid = valid && Read32(input) == 0 && Read32(input) == 0x49454E44 && Read32(input) == 0xAE426082;
            }
            else
            {
                valid = input.ReadByte() == 0xFF && input.ReadByte() == 0xD8;
                input.Position = input.Length - 2;
                valid = valid && input.ReadByte() == 0xFF && input.ReadByte() == 0xD9;
            }
            if (!valid) throw new InvalidDataException("Wrong image format or missing end marker.");
            input.Position = 0;
        }

        static byte Luma(byte[] p, int i)
        {
            return (byte)(16 + ((2991 * p[i + 2] + 10064 * p[i + 1] + 1016 * p[i] + 8192) >> 14));
        }

        // Top-down studio-range BT.709. Average each 2x2 block before rounding chroma.
        void ConvertToNv12()
        {
            byte[] p = pixels, dst = Nv12;
            int uv = Width * Height;
            for (int y = 0; y < Height; y += 2)
            {
                int k = y * Width;
                for (int x = 0; x < Width; x += 2, k += 2)
                {
                    int i = k * 4, j = i + Width * 4;
                    dst[k] = Luma(p, i);
                    dst[k + 1] = Luma(p, i + 4);
                    dst[k + Width] = Luma(p, j);
                    dst[k + Width + 1] = Luma(p, j + 4);
                    int b = p[i] + p[i + 4] + p[j] + p[j + 4];
                    int g = p[i + 1] + p[i + 5] + p[j + 1] + p[j + 5];
                    int r = p[i + 2] + p[i + 6] + p[j + 2] + p[j + 6];
                    dst[uv++] = (byte)(128 + ((-1649 * r - 5547 * g + 7196 * b + 32768) >> 16));
                    dst[uv++] = (byte)(128 + ((7196 * r - 6536 * g - 660 * b + 32768) >> 16));
                }
            }
        }
    }

    // Keep each component open without delete sharing. Inspect the component itself,
    // never a symlink/junction target. CREATE_NEW and the final rename also fail on
    // collisions, even if another process creates an entry after RequireAbsent.
    sealed class DirectoryHandles : IDisposable
    {
        readonly List<SafeFileHandle> handles = new List<SafeFileHandle>();

        public void Pin(string path)
        {
            string current = Path.GetPathRoot(path);
            foreach (string component in path.Substring(current.Length).Split('\\'))
            {
                if (component.Length == 0) continue;
                current = Path.Combine(current, component);
                var handle = Open(current, 0x80, 3, 3, 0x02000000); // FILE_FLAG_BACKUP_SEMANTICS
                handles.Add(handle);
                CheckKind(handle, true);
            }
        }

        public void Dispose()
        {
            foreach (SafeFileHandle handle in handles) handle.Dispose();
        }
    }

    static SafeFileHandle Open(string path, uint access, uint share, uint creation, uint flags)
    {
        SafeFileHandle handle = CreateFile(path, access, share, IntPtr.Zero, creation,
            flags | 0x00200000, IntPtr.Zero); // FILE_FLAG_OPEN_REPARSE_POINT
        if (handle.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error());
        return handle;
    }

    static void CheckKind(SafeFileHandle handle, bool directory)
    {
        long info;
        if (!GetFileInformationByHandleEx(handle, 9, out info, 8)) // FileAttributeTagInfo
            throw new Win32Exception(Marshal.GetLastWin32Error());
        var attributes = (FileAttributes)info;
        if ((attributes & FileAttributes.ReparsePoint) != 0 ||
            ((attributes & FileAttributes.Directory) != 0) != directory)
            throw new IOException("Unexpected file type or reparse point.");
    }

    static void RequireAbsent(string path)
    {
        if (GetFileAttributes(path) != UInt32.MaxValue) throw new IOException("Already exists: " + path);
        int error = Marshal.GetLastWin32Error();
        if (error != 2) throw new Win32Exception(error); // ERROR_FILE_NOT_FOUND
    }

    static void DeleteOnClose(SafeFileHandle handle, bool delete)
    {
        byte[] info = { delete ? (byte)1 : (byte)0 };
        if (!SetFileInformationByHandle(handle, 4, info, info.Length)) // FileDispositionInfo
            throw new Win32Exception(Marshal.GetLastWin32Error());
    }

    static void Publish(SafeFileHandle handle, string target)
    {
        RequireAbsent(target);
        // FILE_RENAME_INFO aligns RootDirectory to a native pointer boundary.
        // Leave ReplaceIfExists = FALSE and RootDirectory = NULL.
        byte[] name = new UnicodeEncoding(false, false, true).GetBytes(target);
        int lengthOffset = 2 * IntPtr.Size;
        byte[] info = new byte[lengthOffset + 4 + name.Length + 2];
        BitConverter.GetBytes(name.Length).CopyTo(info, lengthOffset);
        name.CopyTo(info, lengthOffset + 4);
        DeleteOnClose(handle, false);
        try
        {
            if (!SetFileInformationByHandle(handle, 3, info, info.Length)) // FileRenameInfo
                throw new Win32Exception(Marshal.GetLastWin32Error());
        }
        catch
        {
            DeleteOnClose(handle, true);
            throw;
        }
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern SafeFileHandle CreateFile(string path, uint access, uint share, IntPtr security,
        uint creation, uint flags, IntPtr template);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern uint GetFileAttributes(string path);

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool GetFileInformationByHandleEx(SafeFileHandle handle, int type, out long info, int length);

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool SetFileInformationByHandle(SafeFileHandle handle, int type, byte[] info, int length);

    // The sink writes through the same exclusive handle we verify and rename.
    // Supplying a URL alone would let the sink truncate an existing file.
    [ComVisible(true), ClassInterface(ClassInterfaceType.None)]
    sealed class OutputStream : IStream
    {
        readonly FileStream file;
        public OutputStream(FileStream destination) { file = destination; }
        public void Read(byte[] data, int count, IntPtr read)
        {
            int n = file.Read(data, 0, count);
            if (read != IntPtr.Zero) Marshal.WriteInt32(read, n);
        }
        public void Write(byte[] data, int count, IntPtr written)
        {
            file.Write(data, 0, count);
            if (written != IntPtr.Zero) Marshal.WriteInt32(written, count);
        }
        public void Seek(long offset, int origin, IntPtr position)
        {
            long pos = file.Seek(offset, (SeekOrigin)origin);
            if (position != IntPtr.Zero) Marshal.WriteInt64(position, pos);
        }
        public void SetSize(long length) { file.SetLength(length); }
        public void Commit(int flags) { file.Flush(); }
        public void Stat(out System.Runtime.InteropServices.ComTypes.STATSTG stat, int flags)
        {
            stat = new System.Runtime.InteropServices.ComTypes.STATSTG();
            stat.type = 2; // STGTY_STREAM
            stat.grfMode = 2; // STGM_READWRITE
            stat.cbSize = file.Length;
        }
        public void Revert() { throw new NotImplementedException(); }
        public void LockRegion(long start, long length, int type) { throw new NotImplementedException(); }
        public void UnlockRegion(long start, long length, int type) { throw new NotImplementedException(); }
        public void Clone(out IStream copy) { throw new NotImplementedException(); }
        public void CopyTo(IStream to, long count, IntPtr read, IntPtr written) { throw new NotImplementedException(); }
    }

    static void Encode(FileStream file, List<string> frames, Frame image, ref string stage)
    {
        IMFByteStream stream = null;
        IMFAttributes attributes = null;
        IMFSinkWriter writer = null;
        IMFMediaType output = null, input = null;
        try
        {
            stage = "creating MP4 sink";
            MFCreateMFByteStreamOnStream(new OutputStream(file), out stream);
            MFCreateAttributes(out attributes, 1);
            attributes.SetGUID(new Guid("150ff23f-4abc-478b-ac4f-e1916fba1cca"),
                new Guid("dc6cd05d-b9d0-40ef-bd35-fa622c1ab28a")); // MFTranscodeContainerType_MPEG4
            MFCreateSinkWriterFromURL(null, stream, attributes, out writer);
            stage = "configuring H.264";
            MFCreateMediaType(out output);
            Configure((IMFAttributes)output, image, true);
            int index;
            writer.AddStream(output, out index);
            MFCreateMediaType(out input);
            Configure((IMFAttributes)input, image, false);
            writer.SetInputMediaType(index, input, IntPtr.Zero);
            writer.BeginWriting();
            for (int i = 0; i < frames.Count; ++i)
            {
                stage = Path.GetFileName(frames[i]);
                if (i != 0) image.Read(frames[i]);
                WriteFrame(writer, index, image.Nv12, i);
            }
            stage = "finalizing MP4";
            writer.FinalizeWriting();
        }
        finally
        {
            Release(writer);
            Release(input);
            Release(output);
            Release(attributes);
            Release(stream);
        }
    }

    static void Configure(IMFAttributes type, Frame image, bool encode)
    {
        type.SetGUID(new Guid("48eba18e-f8c9-4687-bf11-0a74c9f96a8f"),
            new Guid("73646976-0000-0010-8000-00aa00389b71")); // MFMediaType_Video
        type.SetGUID(new Guid("f7e34c9a-42e8-4714-b74b-cb29d72c35e5"), encode
            ? new Guid("34363248-0000-0010-8000-00aa00389b71")  // H264
            : new Guid("3231564e-0000-0010-8000-00aa00389b71")); // NV12
        type.SetUINT64(new Guid("1652c33d-d6b2-4012-b834-72030849a37d"), ((long)image.Width << 32) | (uint)image.Height);
        type.SetUINT64(new Guid("c459a2e8-3d2c-4e44-b132-fee5156c7bb0"), ((long)Fps << 32) | 1);
        type.SetUINT64(new Guid("c6376a1e-8d0a-4027-be45-6d9a0ad39bb6"), (1L << 32) | 1); // square pixels
        type.SetUINT32(new Guid("e2724bb8-e676-4806-b4b2-a8d6efb44ccd"), 2); // progressive
        type.SetUINT32(new Guid("dbfbe4d7-0740-4ee0-8192-850ab0e21935"), 2); // BT.709 primaries
        type.SetUINT32(new Guid("5fb0fce9-be5c-4935-a811-ec838f8eed93"), 5); // BT.709 transfer
        type.SetUINT32(new Guid("3e23d450-2c75-4d25-a00e-b91670d12327"), 1); // BT.709 matrix
        type.SetUINT32(new Guid("c21b8ee5-b956-4071-8daf-325edf5cab11"), 2); // 16..235
        if (encode)
            type.SetUINT32(new Guid("20332624-fb0d-4d9e-bd0d-cbf6786c102e"),
                Math.Min(40000000, Math.Max(400000, image.Width * image.Height * 6))); // avg bits/s
        else
            type.SetUINT32(new Guid("644b4e48-1e02-4516-b0eb-c01ca9d49ac6"), image.Width); // stride
    }

    static void WriteFrame(IMFSinkWriter writer, int index, byte[] pixels, int i)
    {
        IMFMediaBuffer buffer = null;
        IMFSample sample = null;
        try
        {
            MFCreateMemoryBuffer(pixels.Length, out buffer);
            IntPtr address;
            buffer.Lock(out address, IntPtr.Zero, IntPtr.Zero);
            try { Marshal.Copy(pixels, 0, address, pixels.Length); }
            finally { buffer.Unlock(); }
            buffer.SetCurrentLength(pixels.Length);
            MFCreateSample(out sample);
            sample.AddBuffer(buffer);
            // Round absolute boundaries in 100 ns units, never accumulate a truncated period.
            long start = (i * 10000000L + Fps / 2) / Fps;
            long end = ((i + 1) * 10000000L + Fps / 2) / Fps;
            sample.SetSampleTime(start);
            sample.SetSampleDuration(end - start);
            writer.WriteSample(index, sample);
        }
        finally
        {
            Release(sample);
            Release(buffer);
        }
    }

    static void Release(object value)
    {
        if (value != null) Marshal.ReleaseComObject(value);
    }

    [DllImport("ole32.dll")]
    static extern int CoInitializeEx(IntPtr reserved, int apartment);
    [DllImport("ole32.dll")]
    static extern void CoUninitialize();
    [DllImport("mfplat.dll")]
    static extern int MFStartup(int version, int flags);
    [DllImport("mfplat.dll")]
    static extern int MFShutdown();

    // PreserveSig=false and COM void methods propagate failing HRESULTs as exceptions.
    [DllImport("mfplat.dll", PreserveSig = false)]
    static extern void MFCreateMFByteStreamOnStream(IStream source, out IMFByteStream stream);
    [DllImport("mfplat.dll", PreserveSig = false)]
    static extern void MFCreateAttributes(out IMFAttributes attributes, int capacity);
    [DllImport("mfplat.dll", PreserveSig = false)]
    static extern void MFCreateMediaType(out IMFMediaType type);
    [DllImport("mfplat.dll", PreserveSig = false)]
    static extern void MFCreateMemoryBuffer(int size, out IMFMediaBuffer buffer);
    [DllImport("mfplat.dll", PreserveSig = false)]
    static extern void MFCreateSample(out IMFSample sample);
    [DllImport("mfreadwrite.dll", PreserveSig = false, ExactSpelling = true, CharSet = CharSet.Unicode)]
    static extern void MFCreateSinkWriterFromURL(string url, IMFByteStream stream,
        IMFAttributes attributes, out IMFSinkWriter writer);

    [ComImport, Guid("ad4c1b00-4bf7-422f-9175-756693d9130d"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMFByteStream { }
    [ComImport, Guid("44ae0fa8-ea31-4109-8d2e-4cae4997c555"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMFMediaType { }

    // Unused entries are vtable placeholders in Windows SDK order.
    [ComImport, Guid("2cd2d921-c447-44a7-a13c-4adabfc247e3"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMFAttributes
    {
        void GetItem(); void GetItemType(); void CompareItem(); void Compare();
        void GetUINT32(); void GetUINT64(); void GetDouble(); void GetGUID();
        void GetStringLength(); void GetString(); void GetAllocatedString();
        void GetBlobSize(); void GetBlob(); void GetAllocatedBlob(); void GetUnknown();
        void SetItem(); void DeleteItem(); void DeleteAllItems();
        void SetUINT32([MarshalAs(UnmanagedType.LPStruct)] Guid key, int value);
        void SetUINT64([MarshalAs(UnmanagedType.LPStruct)] Guid key, long value);
        void SetDouble();
        void SetGUID([MarshalAs(UnmanagedType.LPStruct)] Guid key, [MarshalAs(UnmanagedType.LPStruct)] Guid value);
    }

    [ComImport, Guid("045fa593-8799-42b8-bc8d-8968c6453507"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMFMediaBuffer
    {
        void Lock(out IntPtr data, IntPtr capacity, IntPtr length);
        void Unlock();
        void GetCurrentLength();
        void SetCurrentLength(int length);
    }

    [ComImport, Guid("c40a00f2-b93a-4d80-ae8c-5a1c634f58e4"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMFSample
    {
        // IMFAttributes (30 methods)
        void GetItem(); void GetItemType(); void CompareItem(); void Compare();
        void GetUINT32(); void GetUINT64(); void GetDouble(); void GetGUID();
        void GetStringLength(); void GetString(); void GetAllocatedString();
        void GetBlobSize(); void GetBlob(); void GetAllocatedBlob(); void GetUnknown();
        void SetItem(); void DeleteItem(); void DeleteAllItems(); void SetUINT32();
        void SetUINT64(); void SetDouble(); void SetGUID(); void SetString();
        void SetBlob(); void SetUnknown(); void LockStore(); void UnlockStore();
        void GetCount(); void GetItemByIndex(); void CopyAllItems();
        void GetSampleFlags(); void SetSampleFlags(); void GetSampleTime();
        void SetSampleTime(long time);
        void GetSampleDuration();
        void SetSampleDuration(long duration);
        void GetBufferCount(); void GetBufferByIndex(); void ConvertToContiguousBuffer();
        void AddBuffer(IMFMediaBuffer buffer);
    }

    [ComImport, Guid("3137f1cd-fe5e-4805-a5d8-fb477448cb3d"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMFSinkWriter
    {
        void AddStream(IMFMediaType output, out int stream);
        void SetInputMediaType(int stream, IMFMediaType input, IntPtr parameters);
        void BeginWriting();
        void WriteSample(int stream, IMFSample sample);
        void SendStreamTick(); void PlaceMarker(); void NotifyEndOfSegment(); void Flush();
        void FinalizeWriting();
    }

    // Check the finalized, non-fragmented MP4 in place. Skip media payloads by
    // length so a long movie does not have to be copied or decoded a second time.
    static void VerifyMovie(Stream file, int width, int height, int count)
    {
        file.Position = 0;
        FindBox(file, file.Length, "ftyp");
        file.Position = 0;
        long mediaEnd = FindBox(file, file.Length, "mdat");
        long remaining = mediaEnd - file.Position;
        if (remaining < count) throw new InvalidDataException("Empty MP4 payload.");
        file.Position = 0;
        long end = file.Length;
        foreach (string box in new[] { "moov", "trak", "mdia", "minf", "stbl" })
            end = FindBox(file, end, box);
        long start = file.Position;
        long sizes = FindBox(file, end, "stsz");
        if (sizes - file.Position < 12) throw new InvalidDataException("Invalid sample table.");
        file.Position += 4; // version and flags
        uint commonSize = Read32(file);
        if (Read32(file) != count) throw new InvalidDataException("Incorrect MP4 frame count.");
        if (commonSize == 0 && sizes - file.Position < 4L * count)
            throw new InvalidDataException("Incomplete MP4 sample table.");
        for (int i = 0; i < count; ++i)
        {
            uint length = commonSize == 0 ? Read32(file) : commonSize;
            if (length == 0 || length > remaining) throw new InvalidDataException("Invalid MP4 sample length.");
            remaining -= length;
        }
        file.Position = start;
        long description = FindBox(file, end, "stsd");
        file.Position += 8;
        long avc = FindBox(file, description, "avc1");
        if (avc - file.Position < 78) throw new InvalidDataException("Invalid H.264 sample description.");
        file.Position += 24;
        if (Read32(file) != ((width << 16) | height))
            throw new InvalidDataException("Incorrect MP4 dimensions.");
        file.Position += 50; // rest of VisualSampleEntry
        long config = FindBox(file, avc, "avcC");
        if (config - file.Position < 7 || file.ReadByte() != 1)
            throw new InvalidDataException("Missing H.264 decoder configuration.");
    }

    static long FindBox(Stream file, long end, string name)
    {
        while (end - file.Position >= 8)
        {
            long start = file.Position, size = Read32(file);
            uint type = Read32(file);
            if (size == 1)
            {
                if (end - file.Position < 8) break;
                size = ((long)Read32(file) << 32) | Read32(file);
            }
            else if (size == 0) size = end - start;
            if (size < file.Position - start || size > end - start) break;
            if (type == ((name[0] << 24) | (name[1] << 16) | (name[2] << 8) | name[3]))
                return start + size;
            file.Position = start + size;
        }
        throw new InvalidDataException("Missing or invalid MP4 box " + name + ".");
    }

    static uint Read32(Stream file)
    {
        uint result = 0;
        for (int i = 0; i < 4; ++i)
        {
            int b = file.ReadByte();
            if (b < 0) throw new EndOfStreamException();
            result = (result << 8) | (uint)b;
        }
        return result;
    }
}
