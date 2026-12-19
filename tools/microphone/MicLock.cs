using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;

namespace SayAll.MicLock
{
    public sealed class Endpoint
    {
        public string Id { get; private set; }
        public string Name { get; private set; }

        internal Endpoint(string id, string name) { Id = id; Name = name; }
    }

    public static class Audio
    {
        public static readonly string TargetId = System.Environment.GetEnvironmentVariable("MICLOCK_ENDPOINT_ID") ?? "";
        public static readonly string TargetName = System.Environment.GetEnvironmentVariable("MICLOCK_ENDPOINT_NAME") ?? "";
        public static readonly string[] Roles = { "Console", "Multimedia", "Communications" };
        private const int Render = 0, Capture = 1;
        private const int NotFound = unchecked((int)0x80070490);
        private static readonly Guid EnumeratorClass = new Guid("BCDE0395-E52F-467C-8E3D-C4579291692E");
        private static readonly Guid PolicyClass = new Guid("870AF99C-171D-4F9E-AF0D-E63DF40C2BC9");

        private static object Create(Guid clsid)
        {
            return Activator.CreateInstance(Type.GetTypeFromCLSID(clsid, true));
        }

        private static void Release(object value)
        {
            if (value != null) Marshal.ReleaseComObject(value);
        }

        private static Endpoint Describe(IMMDevice device)
        {
            string id;
            device.GetId(out id);
            IPropertyStore store;
            device.OpenPropertyStore(0, out store);
            try
            {
                var key = new PropertyKey { Format = new Guid("A45C254E-DF1C-4EFD-8020-67D146A850E0"), Id = 14 };
                // PROPVARIANT is at most 24 bytes on Windows x64, with its pointer at offset 8.
                var value = new PropVariant();
                try
                {
                    store.GetValue(ref key, out value);
                    return new Endpoint(id, value.Type == 31 ? Marshal.PtrToStringUni(value.Pointer) : null);
                }
                finally { PropVariantClear(ref value); }
            }
            finally { Release(store); }
        }

        public static Endpoint[] ActiveCapture()
        {
            var enumerator = (IMMDeviceEnumerator)Create(EnumeratorClass);
            IMMDeviceCollection collection = null;
            try
            {
                enumerator.EnumAudioEndpoints(Capture, 1, out collection);
                uint count;
                collection.GetCount(out count);
                var endpoints = new List<Endpoint>();
                for (uint index = 0; index < count; index++)
                {
                    IMMDevice device;
                    collection.Item(index, out device);
                    try { endpoints.Add(Describe(device)); }
                    finally { Release(device); }
                }
                return endpoints.ToArray();
            }
            finally { Release(collection); Release(enumerator); }
        }

        public static Endpoint SelectTarget(Endpoint[] endpoints)
        {
            Endpoint named = null;
            int matches = 0;
            foreach (Endpoint endpoint in endpoints)
            {
                if (SameId(endpoint.Id, TargetId)) return endpoint;
                if (String.Equals(endpoint.Name, TargetName, StringComparison.Ordinal))
                {
                    named = endpoint;
                    matches++;
                }
            }
            return matches == 1 ? named : null;
        }

        public static bool SameId(string first, string second)
        {
            return String.Equals(first, second, StringComparison.OrdinalIgnoreCase);
        }

        public static Endpoint[] Defaults(bool capture)
        {
            var enumerator = (IMMDeviceEnumerator)Create(EnumeratorClass);
            try
            {
                var defaults = new Endpoint[Roles.Length];
                for (int role = 0; role < defaults.Length; role++)
                {
                    IMMDevice device;
                    int result = enumerator.GetDefaultAudioEndpoint(capture ? Capture : Render, role, out device);
                    if (result == NotFound) continue;
                    Marshal.ThrowExceptionForHR(result);
                    try { defaults[role] = Describe(device); }
                    finally { Release(device); }
                }
                return defaults;
            }
            finally { Release(enumerator); }
        }

        // Used by rollback and live verification. Validate all requested IDs before writing any role.
        public static void SetCaptureDefaults(string[] ids)
        {
            if (ids == null || ids.Length != Roles.Length) throw new ArgumentException("Expected three capture role IDs.");
            Endpoint[] active = ActiveCapture();
            foreach (string id in ids)
            {
                if (String.IsNullOrEmpty(id) || !Array.Exists(active, endpoint => SameId(endpoint.Id, id)))
                    throw new InvalidOperationException("Capture endpoint is unavailable: " + id);
            }
            SetDefaults(ids);
        }

        private static void SetDefaults(string[] ids)
        {
            Endpoint[] current = Defaults(true);
            IPolicyConfig policy = null;
            try
            {
                for (int role = 0; role < ids.Length; role++)
                {
                    if (current[role] != null && SameId(current[role].Id, ids[role])) continue;
                    if (policy == null) policy = (IPolicyConfig)Create(PolicyClass);
                    policy.SetDefaultEndpoint(ids[role], role);
                }
            }
            finally { Release(policy); }
        }

        internal static void Enforce()
        {
            Endpoint target = SelectTarget(ActiveCapture());
            if (target != null) SetDefaults(new[] { target.Id, target.Id, target.Id });
        }

        [DllImport("ole32.dll")]
        private static extern int PropVariantClear(ref PropVariant value);

        [StructLayout(LayoutKind.Sequential)]
        private struct PropertyKey { public Guid Format; public uint Id; }

        [StructLayout(LayoutKind.Explicit, Size = 24)]
        private struct PropVariant
        {
            [FieldOffset(0)] public ushort Type;
            [FieldOffset(8)] public IntPtr Pointer;
        }

        [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IMMDeviceEnumerator
        {
            void EnumAudioEndpoints(int flow, uint states, out IMMDeviceCollection devices);
            [PreserveSig] int GetDefaultAudioEndpoint(int flow, int role, out IMMDevice device);
        }

        [ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IMMDeviceCollection
        {
            void GetCount(out uint count);
            void Item(uint index, out IMMDevice device);
        }

        [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IMMDevice
        {
            void Activate(); // Reserved vtable slot.
            void OpenPropertyStore(uint access, out IPropertyStore store);
            void GetId([MarshalAs(UnmanagedType.LPWStr)] out string id);
        }

        [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IPropertyStore
        {
            void GetCount(out uint count);
            void GetAt(uint index, out PropertyKey key);
            void GetValue(ref PropertyKey key, out PropVariant value);
        }

        [ComImport, Guid("F8679F50-850A-41CF-9C72-430F290290C8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IPolicyConfig
        {
            // Only SetDefaultEndpoint is called. The preceding methods reserve vtable slots.
            void GetMixFormat();
            void GetDeviceFormat();
            void ResetDeviceFormat();
            void SetDeviceFormat();
            void GetProcessingPeriod();
            void SetProcessingPeriod();
            void GetShareMode();
            void SetShareMode();
            void GetPropertyValue();
            void SetPropertyValue();
            void SetDefaultEndpoint([MarshalAs(UnmanagedType.LPWStr)] string id, int role);
        }
    }

    internal static class Program
    {
        [MTAThread]
        private static void Main()
        {
            using (var mutex = new Mutex(false, @"Local\SayAll.MicLock"))
            {
                try { if (!mutex.WaitOne(0)) return; }
                catch (AbandonedMutexException) { } // Ownership transfers to this process.
                try { Run(); }
                finally { mutex.ReleaseMutex(); }
            }
        }

        private static void Run()
        {
            string directory = AppDomain.CurrentDomain.BaseDirectory;
            string pause = Path.Combine(directory, "paused");
            string lastError = Path.Combine(directory, "last-error.txt");
            string previousError = null;
            for (;;)
            {
                try
                {
                    if (!File.Exists(pause)) Audio.Enforce();
                    File.Delete(lastError);
                    previousError = null;
                }
                catch (Exception exception)
                {
                    if (!(exception is COMException || exception is InvalidCastException ||
                          exception is IOException || exception is UnauthorizedAccessException)) throw;
                    if (exception.Message != previousError)
                    {
                        try { File.WriteAllText(lastError, DateTimeOffset.Now.ToString("o") + " " + exception.Message); }
                        catch (IOException) { }
                        catch (UnauthorizedAccessException) { }
                        previousError = exception.Message;
                    }
                }
                Thread.Sleep(3000);
            }
        }
    }
}
