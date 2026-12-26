using System;
using System.Collections;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;

namespace LunarLieutenantLauncher
{
    public class ReleaseInfo
    {
        public string TagName;
        public string ReleaseName;
        public string DisplayVersion;
        public string AssetUpdatedAt;
        public string HtmlUrl;
        public string AssetName;
        public string DownloadUrl;
        public long AssetSize;
    }

    public class LauncherForm : Form
    {
        private const string RepoOwner = "YuralGonnadi";
        private const string RepoName = "lunar-lieutenant";
        private const string LatestReleaseApi = "https://api.github.com/repos/" + RepoOwner + "/" + RepoName + "/releases/latest";
        private const string ReleasesPageUrl = "https://github.com/" + RepoOwner + "/" + RepoName + "/releases";
        private const string GameExeName = "LunarLieutenant.exe";
        private const string PreferredAssetName = "LunarLieutenant-win64.zip";

        private readonly string _baseDir;
        private readonly string _gameDir;
        private readonly string _passThroughArgs;

        private Label _lblSubtitle;
        private Label _lblVersion;
        private Label _lblStatus;
        private ProgressBar _progressBar;
        private ComboBox _cmbRenderer;
        private Button _btnPrimary;
        private Button _btnCheck;
        private LinkLabel _lnkFolder;
        private LinkLabel _lnkReleases;

        private ReleaseInfo _latestRelease;
        private string _installedVersion = "";
        private bool _busy = false;
        private bool _updateAvailable = false;

        public LauncherForm(string[] args)
        {
            _baseDir = AppDomain.CurrentDomain.BaseDirectory;
            _gameDir = Path.Combine(_baseDir, "game");
            _passThroughArgs = args != null && args.Length > 0 ? string.Join(" ", args) : "";

            InitializeUi();
            Shown += async (s, e) => await CheckForUpdatesAsync();
        }

        private void InitializeUi()
        {
            Text = "Lunar Lieutenant // Orbital Launcher";
            ClientSize = new Size(560, 358);
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = Color.FromArgb(13, 20, 38);
            ForeColor = Color.FromArgb(232, 240, 255);
            DoubleBuffered = true;

            var headerPanel = new Panel
            {
                Location = new Point(0, 0),
                Size = new Size(560, 86),
                BackColor = Color.FromArgb(18, 29, 54)
            };
            headerPanel.Paint += (s, e) =>
            {
                using (var br = new LinearGradientBrush(headerPanel.ClientRectangle,
                    Color.FromArgb(22, 38, 72), Color.FromArgb(12, 20, 40), 90f))
                {
                    e.Graphics.FillRectangle(br, headerPanel.ClientRectangle);
                }
                using (var pen = new Pen(Color.FromArgb(88, 176, 255), 2f))
                {
                    e.Graphics.DrawLine(pen, 0, headerPanel.Height - 1, headerPanel.Width, headerPanel.Height - 1);
                }
            };
            Controls.Add(headerPanel);

            var lblTitle = new Label
            {
                Text = "LUNAR LIEUTENANT",
                Font = new Font("Segoe UI", 21f, FontStyle.Bold),
                ForeColor = Color.FromArgb(250, 228, 92),
                BackColor = Color.Transparent,
                AutoSize = true,
                Location = new Point(24, 16)
            };
            headerPanel.Controls.Add(lblTitle);

            _lblSubtitle = new Label
            {
                Text = "GITHUB RELEASES AUTO-UPDATER // STEAM P2P & LAN READY",
                UseMnemonic = false,
                Font = new Font("Segoe UI", 8.5f, FontStyle.Bold),
                ForeColor = Color.FromArgb(148, 188, 238),
                BackColor = Color.Transparent,
                AutoSize = true,
                Location = new Point(26, 56)
            };
            headerPanel.Controls.Add(_lblSubtitle);

            _lblVersion = new Label
            {
                Text = "Installed: checking...   |   Latest: checking...",
                Font = new Font("Consolas", 9.5f, FontStyle.Bold),
                ForeColor = Color.FromArgb(170, 206, 246),
                AutoSize = false,
                Size = new Size(512, 22),
                Location = new Point(24, 104)
            };
            Controls.Add(_lblVersion);

            _lblStatus = new Label
            {
                Text = "Contacting GitHub Releases...",
                Font = new Font("Segoe UI", 9.5f, FontStyle.Regular),
                ForeColor = Color.FromArgb(220, 232, 248),
                AutoSize = false,
                Size = new Size(512, 42),
                Location = new Point(24, 132)
            };
            Controls.Add(_lblStatus);

            _progressBar = new ProgressBar
            {
                Location = new Point(24, 182),
                Size = new Size(512, 20),
                Minimum = 0,
                Maximum = 100,
                Value = 0,
                Style = ProgressBarStyle.Continuous
            };
            Controls.Add(_progressBar);

            var lblRenderer = new Label
            {
                Text = "RENDERER:",
                Font = new Font("Segoe UI", 8.5f, FontStyle.Bold),
                ForeColor = Color.FromArgb(164, 198, 240),
                AutoSize = true,
                Location = new Point(24, 214)
            };
            Controls.Add(lblRenderer);

            _cmbRenderer = new ComboBox
            {
                DropDownStyle = ComboBoxStyle.DropDownList,
                Font = new Font("Segoe UI", 9f, FontStyle.Regular),
                BackColor = Color.FromArgb(24, 38, 68),
                ForeColor = Color.FromArgb(232, 242, 255),
                FlatStyle = FlatStyle.Flat,
                Location = new Point(108, 210),
                Size = new Size(428, 24)
            };
            _cmbRenderer.Items.AddRange(new object[]
            {
                "Auto (Forward+ Default)",
                "Forward+ (4K / Ultra Desktop)",
                "Forward Mobile (Recommended for Laptops / iGPU)",
                "OpenGL3 Compatibility (Old / Low-End Laptops)"
            });
            _cmbRenderer.SelectedIndex = ReadSavedRendererIndex();
            _cmbRenderer.SelectedIndexChanged += (s, e) => SaveRendererIndex(_cmbRenderer.SelectedIndex);
            Controls.Add(_cmbRenderer);

            _btnPrimary = new Button
            {
                Text = "CHECKING...",
                Font = new Font("Segoe UI", 11.5f, FontStyle.Bold),
                ForeColor = Color.White,
                BackColor = Color.FromArgb(38, 146, 94),
                FlatStyle = FlatStyle.Flat,
                Location = new Point(24, 248),
                Size = new Size(340, 48),
                Enabled = false,
                Cursor = Cursors.Hand
            };
            _btnPrimary.FlatAppearance.BorderColor = Color.FromArgb(124, 236, 178);
            _btnPrimary.FlatAppearance.BorderSize = 1;
            _btnPrimary.Click += async (s, e) => await OnPrimaryActionAsync();
            Controls.Add(_btnPrimary);

            _btnCheck = new Button
            {
                Text = "CHECK UPDATES",
                Font = new Font("Segoe UI", 9.5f, FontStyle.Bold),
                ForeColor = Color.FromArgb(224, 238, 255),
                BackColor = Color.FromArgb(38, 58, 96),
                FlatStyle = FlatStyle.Flat,
                Location = new Point(378, 248),
                Size = new Size(158, 48),
                Enabled = false,
                Cursor = Cursors.Hand
            };
            _btnCheck.FlatAppearance.BorderColor = Color.FromArgb(106, 152, 216);
            _btnCheck.FlatAppearance.BorderSize = 1;
            _btnCheck.Click += async (s, e) => await CheckForUpdatesAsync();
            Controls.Add(_btnCheck);

            _lnkFolder = new LinkLabel
            {
                Text = "Open Game Folder",
                Font = new Font("Segoe UI", 8.5f, FontStyle.Regular),
                LinkColor = Color.FromArgb(128, 192, 255),
                ActiveLinkColor = Color.White,
                AutoSize = true,
                Location = new Point(24, 314)
            };
            _lnkFolder.Click += (s, e) =>
            {
                string target = Directory.Exists(_gameDir) ? _gameDir : _baseDir;
                Process.Start("explorer.exe", target);
            };
            Controls.Add(_lnkFolder);

            _lnkReleases = new LinkLabel
            {
                Text = "GitHub Releases (" + RepoOwner + "/" + RepoName + ")",
                Font = new Font("Segoe UI", 8.5f, FontStyle.Regular),
                LinkColor = Color.FromArgb(128, 192, 255),
                ActiveLinkColor = Color.White,
                AutoSize = true,
                Location = new Point(260, 314)
            };
            _lnkReleases.Click += (s, e) =>
            {
                string url = (_latestRelease != null && !string.IsNullOrEmpty(_latestRelease.HtmlUrl))
                    ? _latestRelease.HtmlUrl : ReleasesPageUrl;
                Process.Start(url);
            };
            Controls.Add(_lnkReleases);
        }

        private string ResolveInstalledExePath()
        {
            string nested = Path.Combine(_gameDir, GameExeName);
            if (File.Exists(nested)) return nested;
            string sibling = Path.Combine(_baseDir, GameExeName);
            if (File.Exists(sibling)) return sibling;
            return null;
        }

        private string ReadInstalledVersion()
        {
            string nestedVer = Path.Combine(_gameDir, "version.txt");
            if (File.Exists(nestedVer))
            {
                return File.ReadAllText(nestedVer).Trim();
            }
            string siblingVer = Path.Combine(_baseDir, "version.txt");
            if (File.Exists(siblingVer))
            {
                return File.ReadAllText(siblingVer).Trim();
            }
            return ResolveInstalledExePath() != null ? "local" : "not installed";
        }

        private void RefreshLabels(string latestText)
        {
            _installedVersion = ReadInstalledVersion();
            _lblVersion.Text = string.Format("Installed: {0}   |   Latest: {1}", _installedVersion, latestText);
        }

        private void SetBusy(bool busy)
        {
            _busy = busy;
            _btnPrimary.Enabled = !busy;
            _btnCheck.Enabled = !busy;
        }

        private async Task CheckForUpdatesAsync()
        {
            if (_busy) return;
            SetBusy(true);
            _progressBar.Value = 0;
            _latestRelease = null;
            _updateAvailable = false;
            RefreshLabels("checking...");
            _lblStatus.Text = "Checking GitHub Releases for the latest build...";

            try
            {
                _latestRelease = await Task.Run(() => FetchLatestRelease());
                string installedExe = ResolveInstalledExePath();
                string latestVer = _latestRelease.DisplayVersion;
                RefreshLabels(latestVer);

                bool hasAsset = !string.IsNullOrEmpty(_latestRelease.DownloadUrl);
                bool versionDiffers = !string.Equals(_installedVersion, latestVer, StringComparison.OrdinalIgnoreCase);
                string stampPath = Path.Combine(_gameDir, ".release_stamp");
                string installedStamp = File.Exists(stampPath) ? File.ReadAllText(stampPath).Trim() : "";
                bool stampDiffers = !string.IsNullOrEmpty(_latestRelease.AssetUpdatedAt) &&
                    !string.IsNullOrEmpty(installedStamp) &&
                    !string.Equals(installedStamp, _latestRelease.AssetUpdatedAt, StringComparison.OrdinalIgnoreCase);

                if (hasAsset && (installedExe == null || versionDiffers || stampDiffers))
                {
                    _updateAvailable = true;
                    double mb = _latestRelease.AssetSize / (1024.0 * 1024.0);
                    _lblStatus.Text = installedExe == null
                        ? string.Format("Ready to download Lunar Lieutenant {0} ({1:0.1} MB).", latestVer, mb)
                        : string.Format("Update available: {0} -> {1} ({2:0.1} MB).", _installedVersion, latestVer, mb);
                    _btnPrimary.Text = installedExe == null ? "INSTALL & PLAY " + latestVer : "UPDATE TO " + latestVer;
                    _btnPrimary.BackColor = Color.FromArgb(30, 122, 206);
                }
                else if (installedExe != null)
                {
                    _updateAvailable = false;
                    _lblStatus.Text = "Up to date! Make sure Steam is running for Steam lobbies (or use LAN Direct IP).";
                    _btnPrimary.Text = "PLAY LUNAR LIEUTENANT";
                    _btnPrimary.BackColor = Color.FromArgb(34, 152, 92);
                }
                else
                {
                    _updateAvailable = false;
                    _lblStatus.Text = "Release " + latestVer + " found, but no Windows .zip asset is attached yet.";
                    _btnPrimary.Text = "NO BUILD AVAILABLE";
                    _btnPrimary.BackColor = Color.FromArgb(90, 96, 112);
                }
            }
            catch (WebException wex)
            {
                string installedExe = ResolveInstalledExePath();
                string errDetail = wex.Message;
                var resp = wex.Response as HttpWebResponse;
                if (resp != null && resp.StatusCode == HttpStatusCode.NotFound)
                {
                    RefreshLabels("none published");
                    errDetail = "No GitHub Release has been published yet.";
                }
                else
                {
                    RefreshLabels("offline");
                }

                if (installedExe != null)
                {
                    _lblStatus.Text = errDetail + " Installed build is ready to launch offline.";
                    _btnPrimary.Text = "PLAY INSTALLED BUILD";
                    _btnPrimary.BackColor = Color.FromArgb(34, 152, 92);
                }
                else
                {
                    _lblStatus.Text = errDetail + " Publish a release with " + PreferredAssetName + " or place LunarLieutenant.exe here.";
                    _btnPrimary.Text = "RETRY CHECK";
                    _btnPrimary.BackColor = Color.FromArgb(164, 108, 32);
                }
            }
            catch (Exception ex)
            {
                RefreshLabels("error");
                _lblStatus.Text = "Update check failed: " + ex.Message;
                _btnPrimary.Text = ResolveInstalledExePath() != null ? "PLAY INSTALLED BUILD" : "RETRY CHECK";
                _btnPrimary.BackColor = ResolveInstalledExePath() != null
                    ? Color.FromArgb(34, 152, 92) : Color.FromArgb(164, 108, 32);
            }
            finally
            {
                SetBusy(false);
                if (_btnPrimary.Text == "NO BUILD AVAILABLE")
                {
                    _btnPrimary.Enabled = false;
                }
            }
        }

        private ReleaseInfo FetchLatestRelease()
        {
            ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072 | SecurityProtocolType.Tls12;
            var req = (HttpWebRequest)WebRequest.Create(LatestReleaseApi);
            req.UserAgent = "LunarLieutenantLauncher/1.0";
            req.Accept = "application/vnd.github+json";
            req.Timeout = 15000;

            using (var resp = (HttpWebResponse)req.GetResponse())
            using (var reader = new StreamReader(resp.GetResponseStream()))
            {
                string json = reader.ReadToEnd();
                var ser = new JavaScriptSerializer { MaxJsonLength = 16 * 1024 * 1024 };
                var root = ser.Deserialize<Dictionary<string, object>>(json);

                string tagName = root.ContainsKey("tag_name") ? Convert.ToString(root["tag_name"]) : "unknown";
                string relName = root.ContainsKey("name") ? Convert.ToString(root["name"]) : "";
                string displayVer = (!string.IsNullOrWhiteSpace(relName) &&
                    (string.Equals(tagName, "main", StringComparison.OrdinalIgnoreCase) || relName.StartsWith("v", StringComparison.OrdinalIgnoreCase)))
                    ? relName.Trim() : tagName.Trim();

                var info = new ReleaseInfo
                {
                    TagName = tagName,
                    ReleaseName = relName,
                    DisplayVersion = displayVer,
                    HtmlUrl = root.ContainsKey("html_url") ? Convert.ToString(root["html_url"]) : ReleasesPageUrl
                };

                if (root.ContainsKey("assets") && root["assets"] is IEnumerable && !(root["assets"] is string))
                {
                    var assets = (IEnumerable)root["assets"];
                    foreach (var aObj in assets)
                    {
                        var a = aObj as Dictionary<string, object>;
                        if (a == null) continue;
                        string name = a.ContainsKey("name") ? Convert.ToString(a["name"]) : "";
                        string url = a.ContainsKey("browser_download_url") ? Convert.ToString(a["browser_download_url"]) : "";
                        long sz = a.ContainsKey("size") ? Convert.ToInt64(a["size"]) : 0;
                        string updated = a.ContainsKey("updated_at") ? Convert.ToString(a["updated_at"]) : "";

                        if (string.Equals(name, PreferredAssetName, StringComparison.OrdinalIgnoreCase))
                        {
                            info.AssetName = name;
                            info.DownloadUrl = url;
                            info.AssetSize = sz;
                            info.AssetUpdatedAt = updated;
                            break;
                        }
                        if (string.IsNullOrEmpty(info.DownloadUrl) &&
                            name.EndsWith(".zip", StringComparison.OrdinalIgnoreCase))
                        {
                            info.AssetName = name;
                            info.DownloadUrl = url;
                            info.AssetSize = sz;
                            info.AssetUpdatedAt = updated;
                        }
                    }
                }
                return info;
            }
        }

        private async Task OnPrimaryActionAsync()
        {
            if (_busy) return;
            if (_btnPrimary.Text == "RETRY CHECK")
            {
                await CheckForUpdatesAsync();
                return;
            }
            if (_updateAvailable && _latestRelease != null && !string.IsNullOrEmpty(_latestRelease.DownloadUrl))
            {
                bool ok = await DownloadAndInstallAsync(_latestRelease);
                if (ok)
                {
                    LaunchGame();
                }
                return;
            }
            LaunchGame();
        }

        private async Task<bool> DownloadAndInstallAsync(ReleaseInfo rel)
        {
            SetBusy(true);
            string tempZip = Path.Combine(Path.GetTempPath(), "LunarLieutenant_" + Guid.NewGuid().ToString("N") + ".zip");
            string stageDir = Path.Combine(_baseDir, "game_staging");

            try
            {
                ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072 | SecurityProtocolType.Tls12;
                _lblStatus.Text = "Downloading " + rel.AssetName + "...";
                _progressBar.Value = 0;

                using (var wc = new WebClient())
                {
                    wc.Headers.Add("User-Agent", "LunarLieutenantLauncher/1.0");
                    wc.DownloadProgressChanged += (s, e) =>
                    {
                        if (InvokeRequired)
                        {
                            BeginInvoke((Action)(() => UpdateDownloadProgress(e)));
                        }
                        else
                        {
                            UpdateDownloadProgress(e);
                        }
                    };
                    await wc.DownloadFileTaskAsync(new Uri(rel.DownloadUrl), tempZip);
                }

                _lblStatus.Text = "Extracting update into game\\ ...";
                _progressBar.Style = ProgressBarStyle.Marquee;

                await Task.Run(() =>
                {
                    if (Directory.Exists(stageDir)) Directory.Delete(stageDir, true);
                    Directory.CreateDirectory(stageDir);
                    ZipFile.ExtractToDirectory(tempZip, stageDir);

                    string stagedExe = Path.Combine(stageDir, GameExeName);
                    if (!File.Exists(stagedExe))
                    {
                        // Handle zip wrapped in a single top-level folder
                        var subDirs = Directory.GetDirectories(stageDir);
                        if (subDirs.Length == 1 && File.Exists(Path.Combine(subDirs[0], GameExeName)))
                        {
                            string inner = subDirs[0];
                            foreach (string f in Directory.GetFiles(inner))
                            {
                                File.Copy(f, Path.Combine(stageDir, Path.GetFileName(f)), true);
                            }
                            Directory.Delete(inner, true);
                        }
                    }

                    if (!File.Exists(Path.Combine(stageDir, GameExeName)))
                    {
                        throw new InvalidOperationException("Archive did not contain " + GameExeName);
                    }

                    Directory.CreateDirectory(_gameDir);
                    foreach (string srcFile in Directory.GetFiles(stageDir, "*", SearchOption.AllDirectories))
                    {
                        string relPath = srcFile.Substring(stageDir.Length).TrimStart(Path.DirectorySeparatorChar);
                        string dstFile = Path.Combine(_gameDir, relPath);
                        Directory.CreateDirectory(Path.GetDirectoryName(dstFile));
                        File.Copy(srcFile, dstFile, true);
                    }

                    File.WriteAllText(Path.Combine(_gameDir, "version.txt"), rel.DisplayVersion);
                    if (!string.IsNullOrEmpty(rel.AssetUpdatedAt))
                    {
                        File.WriteAllText(Path.Combine(_gameDir, ".release_stamp"), rel.AssetUpdatedAt);
                    }
                    Directory.Delete(stageDir, true);
                });

                _progressBar.Style = ProgressBarStyle.Continuous;
                _progressBar.Value = 100;
                _updateAvailable = false;
                RefreshLabels(rel.DisplayVersion);
                _lblStatus.Text = "Updated to " + rel.DisplayVersion + "! Launching Lunar Lieutenant...";
                _btnPrimary.Text = "PLAY LUNAR LIEUTENANT";
                _btnPrimary.BackColor = Color.FromArgb(34, 152, 92);
                return true;
            }
            catch (Exception ex)
            {
                _progressBar.Style = ProgressBarStyle.Continuous;
                _progressBar.Value = 0;
                _lblStatus.Text = "Update failed: " + ex.Message;
                MessageBox.Show("Failed to install update:\n\n" + ex.Message,
                    "Lunar Lieutenant Launcher", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return false;
            }
            finally
            {
                try { if (File.Exists(tempZip)) File.Delete(tempZip); } catch { }
                try { if (Directory.Exists(stageDir)) Directory.Delete(stageDir, true); } catch { }
                SetBusy(false);
            }
        }

        private void UpdateDownloadProgress(DownloadProgressChangedEventArgs e)
        {
            _progressBar.Value = Math.Max(0, Math.Min(100, e.ProgressPercentage));
            double gotMb = e.BytesReceived / (1024.0 * 1024.0);
            double totMb = e.TotalBytesToReceive > 0 ? e.TotalBytesToReceive / (1024.0 * 1024.0) : 0.0;
            _lblStatus.Text = totMb > 0.0
                ? string.Format("Downloading update... {0:0.0} / {1:0.0} MB ({2}%)", gotMb, totMb, e.ProgressPercentage)
                : string.Format("Downloading update... {0:0.0} MB", gotMb);
        }

        private string GetRendererPrefPath()
        {
            string appData = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
            return Path.Combine(appData, "Godot", "app_userdata", "Lunar Lieutenant", "renderer_mode.txt");
        }

        private int ReadSavedRendererIndex()
        {
            try
            {
                string p = GetRendererPrefPath();
                if (!File.Exists(p)) return 0;
                string m = File.ReadAllText(p).Trim().ToLowerInvariant();
                if (m == "forward_plus") return 1;
                if (m == "mobile") return 2;
                if (m == "gl_compatibility") return 3;
            }
            catch { }
            return 0;
        }

        private void SaveRendererIndex(int idx)
        {
            try
            {
                string p = GetRendererPrefPath();
                Directory.CreateDirectory(Path.GetDirectoryName(p));
                string m = idx == 1 ? "forward_plus" : (idx == 2 ? "mobile" : (idx == 3 ? "gl_compatibility" : ""));
                File.WriteAllText(p, m);
            }
            catch { }
        }

        private string GetSelectedRendererArg()
        {
            int idx = _cmbRenderer != null ? _cmbRenderer.SelectedIndex : 0;
            if (idx == 1) return "--rendering-method forward_plus";
            if (idx == 2) return "--rendering-method mobile";
            if (idx == 3) return "--rendering-method gl_compatibility";
            return "";
        }

        private void LaunchGame()
        {
            string exe = ResolveInstalledExePath();
            if (string.IsNullOrEmpty(exe) || !File.Exists(exe))
            {
                MessageBox.Show("Could not find " + GameExeName + " to launch.",
                    "Lunar Lieutenant Launcher", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return;
            }

            try
            {
                string rendArg = GetSelectedRendererArg();
                string finalArgs = string.IsNullOrEmpty(rendArg)
                    ? _passThroughArgs
                    : (string.IsNullOrEmpty(_passThroughArgs) ? rendArg : rendArg + " " + _passThroughArgs);
                var psi = new ProcessStartInfo
                {
                    FileName = exe,
                    Arguments = finalArgs,
                    WorkingDirectory = Path.GetDirectoryName(exe),
                    UseShellExecute = true
                };
                Process.Start(psi);
                Close();
            }
            catch (Exception ex)
            {
                MessageBox.Show("Failed to launch game:\n\n" + ex.Message,
                    "Lunar Lieutenant Launcher", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
        }
    }

    internal static class Program
    {
        [STAThread]
        private static void Main(string[] args)
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new LauncherForm(args));
        }
    }
}
