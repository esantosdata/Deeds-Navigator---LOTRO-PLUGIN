using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

public sealed class DeedsNavigatorSnapshotFile : IDisposable
{
    private const int FileLinkInformation = 11;
    private const uint FileReadAndWriteAttributes = 0x180;
    private const uint OpenExisting = 3;
    private const int AccessDenied = 5;
    private const int SharingViolation = 32;
    private const int LockViolation = 33;
    private static readonly Encoding Utf8 = new UTF8Encoding(false);

    private readonly string folder;
    private readonly string prefix;
    private readonly string first;
    private readonly string second;
    private readonly byte[] linkInformation;
    private string staged;
    private bool cleaned;

    public DeedsNavigatorSnapshotFile(string destination)
    {
        destination = Path.GetFullPath(destination);
        folder = Path.GetDirectoryName(destination);
        string fileName = Path.GetFileName(destination);
        prefix = fileName + ".";
        first = NewStagingPath();
        second = NewStagingPath();
        staged = first;
        linkInformation = LinkInformation(fileName);
    }

    public bool TryPublish(string text)
    {
        try
        {
            byte[] bytes = Utf8.GetBytes(text);
            // A slow reader can still have the previous file open after the
            // link changes. Wait for it to finish before reusing that file.
            using (var stream = new FileStream(staged, FileMode.Create, FileAccess.Write, FileShare.None))
            {
                stream.Write(bytes, 0, bytes.Length);
            }
        }
        catch (IOException error)
        {
            if (IsBusy(error.HResult & 0xffff)) return false;
            throw;
        }

        // An attributes-only handle can coexist with a reader that declines
        // write or delete sharing. The completed file is published as-is.
        using (SafeFileHandle file = CreateFileW(staged, FileReadAndWriteAttributes,
            FileShare.ReadWrite | FileShare.Delete, IntPtr.Zero, OpenExisting, 0, IntPtr.Zero))
        {
            if (file.IsInvalid)
            {
                int error = Marshal.GetLastWin32Error();
                if (IsBusy(error)) return false;
                throw new Win32Exception(error);
            }

            IoStatusBlock result;
            int status = NtSetInformationFile(file, out result, linkInformation,
                (uint)linkInformation.Length, FileLinkInformation);
            if (status != 0)
            {
                int error = (int)RtlNtStatusToDosError(status);
                // NTFS can defer the replacement when the destination is open.
                if (error == AccessDenied || IsBusy(error)) return false;
                throw new Win32Exception(error);
            }
        }

        staged = staged == first ? second : first;
        if (!cleaned)
        {
            cleaned = true;
            RemoveRetiredStagingFiles();
        }
        return true;
    }

    public void Dispose()
    {
        // The other staging name still points to the published file.
        // Remove it after the next replacement, not while Lua can open it.
        TryDelete(staged);
    }

    private string NewStagingPath()
    {
        return Path.Combine(folder, prefix + Guid.NewGuid().ToString("N") + ".tmp");
    }

    private void RemoveRetiredStagingFiles()
    {
        foreach (string path in Directory.EnumerateFiles(folder, prefix + "*.tmp"))
        {
            string name = Path.GetFileName(path);
            Guid id;
            if (name.Length == prefix.Length + 36 &&
                name.StartsWith(prefix, StringComparison.OrdinalIgnoreCase) &&
                name.EndsWith(".tmp", StringComparison.OrdinalIgnoreCase) &&
                Guid.TryParseExact(name.Substring(prefix.Length, 32), "N", out id) &&
                !string.Equals(path, first, StringComparison.OrdinalIgnoreCase) &&
                !string.Equals(path, second, StringComparison.OrdinalIgnoreCase))
            {
                TryDelete(path);
            }
        }
    }

    private static void TryDelete(string path)
    {
        try { File.Delete(path); }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }

    private static bool IsBusy(int error)
    {
        return error == SharingViolation || error == LockViolation;
    }

    private static byte[] LinkInformation(string destinationName)
    {
        byte[] name = Encoding.Unicode.GetBytes(destinationName);
        int lengthOffset = Marshal.OffsetOf(typeof(LinkHeader), "NameLength").ToInt32();
        int nameOffset = Marshal.OffsetOf(typeof(LinkHeader), "Name").ToInt32();
        var bytes = new byte[Math.Max(Marshal.SizeOf(typeof(LinkHeader)), nameOffset + name.Length)];
        bytes[0] = 1; // ReplaceIfExists.
        Buffer.BlockCopy(BitConverter.GetBytes(name.Length), 0, bytes, lengthOffset, sizeof(uint));
        Buffer.BlockCopy(name, 0, bytes, nameOffset, name.Length);
        return bytes;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct LinkHeader
    {
        public byte ReplaceIfExists;
        public IntPtr RootDirectory;
        public uint NameLength;
        public ushort Name;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct IoStatusBlock
    {
        public IntPtr Status;
        public UIntPtr Information;
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, ExactSpelling = true, SetLastError = true)]
    private static extern SafeFileHandle CreateFileW(string path, uint access, FileShare sharing,
        IntPtr security, uint creation, uint flags, IntPtr template);

    [DllImport("ntdll.dll", ExactSpelling = true)]
    private static extern int NtSetInformationFile(SafeFileHandle file, out IoStatusBlock status,
        [In] byte[] information, uint length, int informationClass);

    [DllImport("ntdll.dll", ExactSpelling = true)]
    private static extern uint RtlNtStatusToDosError(int status);
}
