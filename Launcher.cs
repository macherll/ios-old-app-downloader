using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("旧版应用下载助手")]
[assembly: AssemblyDescription("iOS 旧版应用版本查询、下载与 IPA 处理工具")]
[assembly: AssemblyProduct("旧版应用下载助手")]
[assembly: AssemblyVersion("2.0.0.0")]
[assembly: AssemblyFileVersion("2.0.0.0")]

static class Program
{
    [STAThread]
    static void Main()
    {
        try
        {
            string baseDir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\', '/');
            string scriptPath = Path.Combine(baseDir, "OldAppDownloader.ps1");
            string ipatoolPath = Path.Combine(baseDir, "ipatool.exe");

            if (!File.Exists(scriptPath))
            {
                MessageBox.Show(
                    "找不到主程序文件 OldAppDownloader.ps1。\n请确保整个压缩包已完整解压后再双击运行。\n\n当前目录：" + baseDir,
                    "旧版应用下载助手",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error);
                return;
            }

            if (!File.Exists(ipatoolPath))
            {
                MessageBox.Show(
                    "找不到核心组件 ipatool.exe。\n请确保整个压缩包已完整解压后再双击运行。\n\n当前目录：" + baseDir,
                    "旧版应用下载助手",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error);
                return;
            }

            string psExe = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.System),
                @"WindowsPowerShell\v1.0\powershell.exe");
            if (!File.Exists(psExe)) psExe = "powershell.exe";

            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = psExe;
            psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + scriptPath + "\"";
            psi.WorkingDirectory = baseDir;
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            // 重要：不要把 STARTUPINFO.wShowWindow 设成 Hidden，否则子进程首个 WinForms 窗口会被 Windows 以隐藏/最小化异常状态创建
            psi.WindowStyle = ProcessWindowStyle.Normal;

            Process.Start(psi);
        }
        catch (Exception ex)
        {
            MessageBox.Show(
                "启动失败：\n" + ex.Message,
                "旧版应用下载助手",
                MessageBoxButtons.OK,
                MessageBoxIcon.Error);
        }
    }
}
