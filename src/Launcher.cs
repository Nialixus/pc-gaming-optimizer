using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Text;

internal static class Program
{
    private const string ScriptResourceName = "embedded.ps1";

    private static int Main()
    {
        string baseDir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
        string tempScript = Path.Combine(
            Path.GetTempPath(),
            "pc-opt-" + Guid.NewGuid().ToString("N") + ".ps1");

        try
        {
            using (Stream stream = Assembly.GetExecutingAssembly().GetManifestResourceStream(ScriptResourceName))
            {
                if (stream == null)
                {
                    Console.Error.WriteLine("[ERROR] Embedded script resource not found.");
                    Console.WriteLine("Press Enter to exit...");
                    Console.ReadLine();
                    return 1;
                }

                using (FileStream fs = new FileStream(tempScript, FileMode.Create, FileAccess.Write, FileShare.None))
                {
                    stream.CopyTo(fs);
                }
            }

            ProcessStartInfo psi = new ProcessStartInfo
            {
                FileName = "powershell.exe",
                Arguments = string.Format(
                    "-NoProfile -ExecutionPolicy Bypass -File \"{0}\" -WorkDir \"{1}\"",
                    tempScript,
                    baseDir),
                UseShellExecute = false,
                WorkingDirectory = baseDir
            };

            using (Process proc = Process.Start(psi))
            {
                if (proc == null)
                {
                    Console.Error.WriteLine("[ERROR] Failed to launch PowerShell.");
                    return 1;
                }
                proc.WaitForExit();
                return proc.ExitCode;
            }
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine("[ERROR] " + ex.Message);
            Console.WriteLine("Press Enter to exit...");
            Console.ReadLine();
            return 1;
        }
        finally
        {
            try
            {
                if (File.Exists(tempScript))
                {
                    File.Delete(tempScript);
                }
            }
            catch
            {
                // Ignore temp cleanup failure
            }
        }
    }
}
