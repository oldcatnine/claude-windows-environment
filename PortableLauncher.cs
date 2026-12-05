using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("Claude Windows Environment")]
[assembly: AssemblyProduct("Claude Windows Environment")]
[assembly: AssemblyDescription("Windows 11 system environment switcher")]
[assembly: AssemblyVersion("0.1.1.0")]
[assembly: AssemblyFileVersion("0.1.1.0")]

internal static class PortableLauncher
{
    private const string GuiName = "EnvironmentSwitch.Gui.ps1";
    private const string BackendName = "EnvironmentSwitch.ps1";

    [STAThread]
    private static int Main(string[] args)
    {
        bool selfTest = args.Length == 1 && args[0] == "--self-test";
        if (args.Length != 0 && !selfTest)
            return 2;

        string session = null;
        try
        {
            string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            string runtime = Path.Combine(local, "CleanIPEnvironmentSwitch", "Runtime");
            session = Path.Combine(runtime, Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(session);

            string gui = Path.Combine(session, GuiName);
            string backend = Path.Combine(session, BackendName);
            ExtractResource(GuiName, gui);
            ExtractResource(BackendName, backend);

            using (File.Open(gui, FileMode.Open, FileAccess.Read, FileShare.Read))
            using (File.Open(backend, FileMode.Open, FileAccess.Read, FileShare.Read))
            {
                string powershell = Path.Combine(Environment.SystemDirectory, "WindowsPowerShell", "v1.0", "powershell.exe");
                string options = "-NoProfile -NonInteractive -STA -ExecutionPolicy RemoteSigned -File \"" + gui + "\"";
                if (selfTest)
                    options += " -SelfTest";

                var startup = new ProcessStartInfo(powershell, options);
                startup.UseShellExecute = false;
                startup.CreateNoWindow = true;
                startup.WorkingDirectory = session;
                using (Process process = Process.Start(startup))
                {
                    if (process == null)
                        throw new InvalidOperationException("Windows PowerShell could not be started.");

                    process.WaitForExit();
                    if (process.ExitCode != 0 && !selfTest)
                        ReportError("图形界面启动失败。Windows PowerShell 退出代码为 " + process.ExitCode + "。");
                    return process.ExitCode;
                }
            }
        }
        catch (Exception exception)
        {
            if (!selfTest)
                ReportError("无法启动图形界面。\r\n" + exception.Message);
            return 1;
        }
        finally
        {
            if (session != null)
                Cleanup(session);
        }
    }

    private static void ExtractResource(string name, string destination)
    {
        using (Stream source = Assembly.GetExecutingAssembly().GetManifestResourceStream(name))
        {
            if (source == null)
                throw new InvalidOperationException("Missing embedded resource: " + name);

            using (FileStream file = File.Open(destination, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                source.CopyTo(file);
        }
    }

    private static void Cleanup(string session)
    {
        try
        {
            if (!Directory.Exists(session))
                return;
            File.Delete(Path.Combine(session, GuiName));
            File.Delete(Path.Combine(session, BackendName));
            Directory.Delete(session);
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }

    private static void ReportError(string text)
    {
        MessageBox.Show(text, "Claude Windows 环境切换", MessageBoxButtons.OK, MessageBoxIcon.Error);
    }
}
