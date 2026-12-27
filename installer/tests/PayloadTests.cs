using System;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Threading;

static class PayloadTests
{
    static string root;
    static int failures;
    static readonly byte[] script = Encoding.UTF8.GetBytes("test compiled script bytes");
    static string ZipPath { get { return Path.Combine(root, "overtime_payload.zip"); } }
    static string Hash(byte[] bytes) { using (var h = SHA256.Create()) return BitConverter.ToString(h.ComputeHash(bytes)).Replace("-", ""); }
    static void Check(bool ok, string message) { if (!ok) throw new Exception(message); }
    static void Test(string name, Action action)
    {
        try { if (File.Exists(ZipPath)) File.Delete(ZipPath); action(); Console.WriteLine("PASS " + name); }
        catch (Exception ex) { failures++; Console.WriteLine("FAIL " + name + ": " + ex.Message); }
    }
    static string Manifest(string fileLine)
    {
        return "OVERTIME-PAYLOAD\t1\nmod_tag\tovertime-1.7-dev\ngame_version\t" + Core.GameVersion +
            "\nvanilla_sha256\t" + Core.VanillaSha + "\nvanilla_size\t" + Core.VanillaSize + "\n" + fileLine + "\n";
    }
    static string FileLine(string target, string entry, byte[] data)
    { return "file\t" + target + "\t" + entry + "\t" + data.Length + "\t" + Hash(data); }
    static string ValidManifest() { return Manifest(FileLine("res://scripts/test.gdc", "scripts/000.gdc", script)); }
    static void Entry(ZipArchive zip, string name, byte[] bytes)
    { using (var s = zip.CreateEntry(name).Open()) s.Write(bytes, 0, bytes.Length); }
    static void Zip(string manifest, Action<ZipArchive> extra)
    {
        using (var fs = File.Create(ZipPath)) using (var zip = new ZipArchive(fs, ZipArchiveMode.Create))
        {
            Entry(zip, "manifest.txt", new UTF8Encoding(false).GetBytes(manifest));
            Entry(zip, "scripts/000.gdc", script);
            if (extra != null) extra(zip);
        }
    }
    static object Load()
    {
        var method = typeof(Core).GetMethod("LoadPayload", new Type[] { typeof(string) });
        Check(method != null, "external payload loader is absent");
        try { return method.Invoke(null, new object[] { ZipPath }); }
        catch (TargetInvocationException ex) { throw ex.InnerException; }
    }
    static void Reject()
    {
        bool rejected = false;
        try { Load(); } catch (InvalidDataException) { rejected = true; } catch (FileNotFoundException) { rejected = true; }
        Check(rejected, "invalid payload was not rejected");
    }
    static string MakeInstalledFixture()
    {
        // Older installers wrote a complete v1 index pair, sometimes without the base hash.
        string dir = MakeVanillaFixture(), path = Path.Combine(dir, Core.PckName);
        long original = new FileInfo(path).Length;
        Core.PckEntry entry;
        using (var fs = File.OpenRead(path)) entry = Core.ReadIndex(fs).Entries["scripts/test.gdc"];
        byte[] md5;
        using (var hash = MD5.Create()) md5 = hash.ComputeHash(script);
        using (var fs = File.OpenWrite(path)) using (var bw = new BinaryWriter(fs))
        {
            fs.Position = original; bw.Write(script);
            fs.Position = entry.FieldPos; bw.Write(original); bw.Write((long)script.Length); bw.Write(md5);
        }
        using (var fs = File.Create(Path.Combine(dir, Core.ResName))) using (var bw = new BinaryWriter(fs))
        {
            bw.Write(0x3852504Du); bw.Write(1u); bw.Write(original); bw.Write(original + script.Length);
            bw.Write(""); bw.Write(Core.GameVersion); bw.Write("overtime-1.6"); bw.Write(1);
            bw.Write("scripts/test.gdc"); bw.Write(entry.Offset); bw.Write(entry.Size); bw.Write(entry.Md5);
            bw.Write(original); bw.Write((long)script.Length); bw.Write(md5);
        }
        return dir;
    }
    static void FailedInstallPreservesFiles(bool corrupt)
    {
        if (corrupt) File.WriteAllBytes(ZipPath, new byte[] { 1, 2, 3 });
        string dir = MakeInstalledFixture();
        string pck = Path.Combine(dir, Core.PckName), restore = Path.Combine(dir, Core.ResName);
        string before = Core.Sha256(pck), restoreBefore = Core.Sha256(restore);
        bool failed = false;
        try { Core.Install(dir, true, delegate(string s) { }); } catch { failed = true; }
        Check(failed, "install should reject unavailable payload even with --force");
        Check(Core.Sha256(pck) == before, "PCK was modified before payload validation");
        Check(File.Exists(restore) && Core.Sha256(restore) == restoreBefore, "restore record was changed before payload validation");
    }
    static string MakeVanillaFixture()
    {
        string dir = Path.Combine(root, "game-" + Guid.NewGuid().ToString("N")); Directory.CreateDirectory(dir);
        byte[] original = Encoding.UTF8.GetBytes("ORIGINAL");
        byte[] path = Encoding.UTF8.GetBytes("scripts/test.gdc");
        using (var fs = File.Create(Path.Combine(dir, Core.PckName))) using (var bw = new BinaryWriter(fs))
        {
            bw.Write(0x43504447u); bw.Write(3u); bw.Write(4u); bw.Write(5u); bw.Write(2u);
            bw.Write(0u); bw.Write(128UL); bw.Write(136UL); fs.Position = 128; bw.Write(original);
            bw.Write(1u); int padded = (path.Length + 3) & ~3; bw.Write((uint)padded); bw.Write(path); bw.Write(new byte[padded - path.Length]);
            bw.Write(128UL); bw.Write((ulong)original.Length); using (var md5 = MD5.Create()) bw.Write(md5.ComputeHash(original)); bw.Write(0u);
        }
        return dir;
    }
    static void CheckCurrentWriteRecovery(string fault, bool shouldRestore)
    {
        Zip(ValidManifest(), null);
        string dir = MakeVanillaFixture(), pck = Path.Combine(dir, Core.PckName);
        string baseline = Core.Sha256(pck);
        bool reached = false, failed = false;
        byte[] observed = null;
        var install = typeof(Core).GetMethod("InstallOpen", BindingFlags.Static | BindingFlags.NonPublic);
        using (var fs = new FileStream(pck, FileMode.Open, FileAccess.ReadWrite, FileShare.None))
        {
            long original = fs.Length;
            long field = Core.ReadIndex(fs).Entries["scripts/test.gdc"].FieldPos;
            Action<string> report = delegate(string message) {
                if (!message.StartsWith("[4/4]")) return;
                reached = true;
                if (fault == "short") fs.SetLength(original + 3);
                else {
                    fs.Position = fault == "baseline" ? 128 : fault == "overrun" ? fs.Length :
                                  fault == "index" ? field + 16 : original;
                    fs.WriteByte(0xFE);
                }
                fs.Flush();
                fs.Position = 0;
                using (var reader = new BinaryReader(fs, Encoding.UTF8, true)) observed = reader.ReadBytes((int)fs.Length);
                if (fault == "baseline") throw new IOException("unrelated data changed");
            };
            try { install.Invoke(null, new object[] { dir, fs, Load(), true, report }); }
            catch (TargetInvocationException ex) { failed = ex.InnerException is IOException; }
        }
        Check(reached && failed, "write verification did not fail for " + fault);
        if (shouldRestore) {
            Check(Core.Sha256(pck) == baseline, "rollback did not restore original for " + fault);
            Check(Directory.GetFiles(dir, Core.ResName + ".failed-*").Length == 1, "missing failure record");
        } else {
            Check(Core.Sha256(pck) == Hash(observed) && File.Exists(Path.Combine(dir, Core.ResName)), "unknown bytes or record modified for " + fault);
        }
    }
    static void ExpectRecoveryRefusal(string dir, string label)
    {
        string pck = Path.Combine(dir, Core.PckName), res = Core.FindRes(dir);
        string before = Core.Sha256(pck), fingerprint = Core.Sha256(res);
        bool advertised = Core.Detect(dir).CanUninstall;
        bool rejected = false;
        try { Core.Uninstall(dir, delegate(string s) { }); } catch { rejected = true; }
        Check(rejected && !advertised && Core.Sha256(pck) == before && File.Exists(res) && Core.Sha256(res) == fingerprint, label + " changed a file or was marked restorable");
    }

    public static int Main()
    {
        root = AppDomain.CurrentDomain.BaseDirectory;
        L.Zh = false;
        Test("missing package cannot revert installed PCK", delegate { FailedInstallPreservesFiles(false); });
        Test("corrupt package cannot revert installed PCK", delegate { FailedInstallPreservesFiles(true); });
        Test("valid external package", delegate {
            Zip(ValidManifest(), null); object snapshot = Load();
            Check((string)snapshot.GetType().GetProperty("Tag").GetValue(snapshot, null) == "overtime-1.7-dev", "wrong tag");
            Check((int)snapshot.GetType().GetProperty("Count").GetValue(snapshot, null) == 1, "wrong count");
            File.Delete(ZipPath);
            Check((string)snapshot.GetType().GetProperty("Tag").GetValue(snapshot, null) == "overtime-1.7-dev", "snapshot depends on open file");
        });
        Test("missing package", delegate { Reject(); });
        Test("game script paths containing spaces", delegate {
            Zip(ValidManifest().Replace("res://scripts/test.gdc", "res://scripts/components/character customization/customization_assigner.gdc"), null);
            Check(((Core.PayloadSnapshot)Load()).Count == 1, "legitimate original game directory was rejected");
        });
        Test("invalid ZIP", delegate { File.WriteAllText(ZipPath, "broken"); Reject(); });
        Test("hash mismatch", delegate { Zip(ValidManifest().Replace(Hash(script), new string('0', 64)), null); Reject(); });
        Test("declared length mismatch", delegate { Zip(ValidManifest().Replace("\t" + script.Length + "\t", "\t1\t"), null); Reject(); });
        Test("duplicate ZIP entry", delegate { Zip(ValidManifest(), delegate(ZipArchive z) { Entry(z, "scripts/000.gdc", script); }); Reject(); });
        Test("extra ZIP entry", delegate { Zip(ValidManifest(), delegate(ZipArchive z) { Entry(z, "extra.txt", script); }); Reject(); });
        Test("directory ZIP entry", delegate { Zip(ValidManifest(), delegate(ZipArchive z) { z.CreateEntry("scripts/"); }); Reject(); });
        Test("missing script entry", delegate { Zip(ValidManifest().Replace("scripts/000.gdc", "scripts/001.gdc"), null); Reject(); });
        Test("duplicate target path", delegate {
            Zip(Manifest(FileLine("res://scripts/test.gdc", "scripts/000.gdc", script) + "\n" + FileLine("res://scripts/test.gdc", "scripts/001.gdc", script)), delegate(ZipArchive z) { Entry(z, "scripts/001.gdc", script); }); Reject();
        });
        Test("traversal target", delegate { Zip(ValidManifest().Replace("res://scripts/test.gdc", "res://scripts/../test.gdc"), null); Reject(); });
        Test("backslash target", delegate { Zip(ValidManifest().Replace("res://scripts/test.gdc", "res://scripts\\test.gdc"), null); Reject(); });
        Test("traversal ZIP entry", delegate { Zip(ValidManifest().Replace("scripts/000.gdc", "../000.gdc"), null); Reject(); });
        Test("game metadata mismatch", delegate { Zip(ValidManifest().Replace(Core.GameVersion, "v9.9.9"), null); Reject(); });
        Test("vanilla hash mismatch", delegate { Zip(ValidManifest().Replace(Core.VanillaSha, new string('1', 64)), null); Reject(); });
        Test("vanilla size mismatch", delegate { Zip(ValidManifest().Replace(Core.VanillaSize.ToString(), "634798101"), null); Reject(); });
        Test("duplicate metadata", delegate { Zip(ValidManifest().Replace("game_version\t", "mod_tag\tovertime-1.7-dev\ngame_version\t"), null); Reject(); });
        Test("missing metadata", delegate { Zip(ValidManifest().Replace("game_version\t" + Core.GameVersion + "\n", ""), null); Reject(); });
        Test("unknown metadata", delegate { Zip(ValidManifest().Replace("game_version\t", "other\tx\ngame_version\t"), null); Reject(); });
        Test("unsafe display tag", delegate { Zip(ValidManifest().Replace("overtime-1.7-dev", "overtime-1.7\rInjected"), null); Reject(); });
        Test("manifest BOM", delegate { Zip("\uFEFF" + ValidManifest(), null); Reject(); });
        Test("manifest blank line", delegate { Zip(ValidManifest() + "\n", null); Reject(); });
        Test("ZIP size bound", delegate { using (var fs = File.Create(ZipPath)) fs.SetLength(32L * 1024 * 1024 + 1); Reject(); });
        Test("single script size bound", delegate { Zip(ValidManifest().Replace("\t" + script.Length + "\t", "\t4194305\t"), null); Reject(); });
        Test("manifest size bound", delegate { Zip(ValidManifest() + new string('x', 128 * 1024), null); Reject(); });
        Test("missing package safe display", delegate { Check(Core.ModTag() != "mp8", "unknown tag is silently advertised as mp8"); });
        Test("uninstall without package", delegate {
            string dir = MakeInstalledFixture(); Core.Uninstall(dir, delegate(string s) { });
            Check(Core.Sha256(Path.Combine(dir, Core.PckName)) == Core.Sha256(Path.Combine(MakeVanillaFixture(), Core.PckName)), "restore did not complete");
            Check(!File.Exists(Path.Combine(dir, Core.ResName)), "restore record not removed");
        });
        Test("synthetic PCK install and missing-package uninstall roundtrip", delegate {
            Zip(ValidManifest(), null); string dir = MakeVanillaFixture(); string pck = Path.Combine(dir, Core.PckName), hash = Core.Sha256(pck);
            Core.Install(dir, true, delegate(string s) { }); Check(Core.Sha256(pck) != hash, "no patch written"); File.Delete(ZipPath);
            Core.Uninstall(dir, delegate(string s) { }); Check(Core.Sha256(pck) == hash, "roundtrip changed original bytes");
        });
        Test("missing target rejected before reverting old mod", delegate {
            Zip(ValidManifest(), null); string dir = MakeVanillaFixture(); Core.Install(dir, true, delegate(string s) { });
            string pck = Path.Combine(dir, Core.PckName), hash = Core.Sha256(pck), restore = Path.Combine(dir, Core.ResName), record = Core.Sha256(restore);
            Zip(ValidManifest().Replace("res://scripts/test.gdc", "res://scripts/missing.gdc"), null);
            bool failed = false; try { Core.Install(dir, true, delegate(string s) { }); } catch { failed = true; }
            Check(failed && Core.Sha256(pck) == hash && File.Exists(restore) && Core.Sha256(restore) == record, "target validation happened after upgrade reverted files");
        });
        Test("rejected upgrade reports the actual restored baseline in both languages", delegate {
            foreach (bool zh in new[] { false, true }) {
                L.Zh = zh;
                Zip(ValidManifest().Replace("overtime-1.7-dev", "overtime-1.6"), null);
                string dir = MakeVanillaFixture(), pck = Path.Combine(dir, Core.PckName);
                string baseline = Core.Sha256(pck);
                Core.Install(dir, true, delegate(string s) { });
                Zip(ValidManifest(), null);
                string error = "";
                try { Core.Install(dir, false, delegate(string s) { }); } catch (Exception ex) { error = ex.Message; }
                Check(error.Length > 0 && Core.Sha256(pck) == baseline && !File.Exists(Path.Combine(dir, Core.ResName)), "expected rejected upgrade to leave the original input baseline");
                Check(!error.Contains("Nothing was changed") && !error.Contains("没有动"), "upgrade message incorrectly claims the previous installation was left intact");
                Check(error.Contains(zh ? "已还原" : "reverted") && error.Contains(zh ? "未安装" : "not installed"), "upgrade message omits the actual outcome");
            }
            L.Zh = false;
        });
        Test("R4 current write recovers a damaged append", delegate { CheckCurrentWriteRecovery("append", true); });
        Test("R4 current write recovers a short append", delegate { CheckCurrentWriteRecovery("short", true); });
        Test("R4 current write recovers a damaged index field", delegate { CheckCurrentWriteRecovery("index", true); });
        Test("R4 current write preserves a changed baseline", delegate { CheckCurrentWriteRecovery("baseline", false); });
        Test("R4 current write preserves bytes beyond its append", delegate { CheckCurrentWriteRecovery("overrun", false); });
        Test("post-write failure restores baseline and keeps evidence", delegate {
            Zip(ValidManifest(), null); string dir = MakeVanillaFixture(); string pck = Path.Combine(dir, Core.PckName), hash = Core.Sha256(pck);
            bool failed = false; try { Core.Install(dir, true, delegate(string s) { if (s.StartsWith("[4/4]")) throw new IOException("injected post-write failure"); }); } catch { failed = true; }
            Check(failed && Core.Sha256(pck) == hash, "failed install did not restore baseline");
            Check(Directory.GetFiles(dir, Core.ResName + "*").Length > 0, "failure evidence disappeared");
        });
        Test("verification detects changed payload bytes with intact index", delegate {
            Zip(ValidManifest(), null); string dir = MakeVanillaFixture(); string pck = Path.Combine(dir, Core.PckName);
            Core.Install(dir, true, delegate(string s) { });
            using (var fs = File.OpenWrite(pck)) { fs.Position = fs.Length - 1; fs.WriteByte(99); }
            var st = Core.Detect(dir);
            Check(st.Kind == Core.Kind.Unknown && !st.CanUninstall && st.RestoreStatus == Core.RestoreState.Mismatch, "verification only checked the index, not installed bytes");
            ExpectRecoveryRefusal(dir, "changed complete payload");
        });
        Test("durable record recovers interrupted append without package", delegate {
            Zip(ValidManifest(), null); string dir = MakeVanillaFixture(); string pck = Path.Combine(dir, Core.PckName), hash = Core.Sha256(pck); long length = new FileInfo(pck).Length;
            Core.Install(dir, true, delegate(string s) { }); File.Delete(ZipPath);
            using (var fs = new FileStream(pck, FileMode.Open, FileAccess.Write)) fs.SetLength(length + script.Length / 2);
            Core.Uninstall(dir, delegate(string s) { }); Check(Core.Sha256(pck) == hash, "partial append could not be restored");
        });
        Test("missing package still identifies restorable installation", delegate {
            string dir = MakeInstalledFixture(); var state = Core.Detect(dir);
            Check(state.Kind.ToString() == "RestorableInstalled" && state.InstalledTag == "overtime-1.6" && state.CanUninstall, "missing package hid installed state");
        });
        Test("validated snapshot survives package replacement during install", delegate {
            Zip(ValidManifest(), null); string dir = MakeVanillaFixture();
            Core.Install(dir, true, delegate(string s) { if (s.StartsWith("[2/4]")) File.WriteAllText(ZipPath, "changed after validation"); });
            Check(Core.Detect(dir).InstalledTag == "overtime-1.7-dev", "install tag did not come from validated snapshot");
        });
        Test("concurrent operation on same folder is rejected", delegate {
            Zip(ValidManifest(), null); string dir = MakeVanillaFixture();
            using (var ready = new ManualResetEvent(false)) using (var release = new ManualResetEvent(false))
            {
                Exception workerError = null;
                var worker = new Thread(delegate() { try { Core.Install(dir, true, delegate(string s) { if (s.StartsWith("[3/4]")) { ready.Set(); if (!release.WaitOne(5000)) throw new Exception("test synchronization timeout"); } }); } catch(Exception ex) { workerError = ex; } });
                worker.Start(); bool blocked = false;
                try { Check(ready.WaitOne(5000), "first install never reached held operation"); try { Core.Uninstall(dir, delegate(string s) { }); } catch(IOException ex) { blocked = ex.Message.Contains("Another installer"); } }
                finally { release.Set(); worker.Join(5000); }
                Check(blocked, "second operation was not blocked by the folder mutex"); Check(workerError == null, "first install failed");
            }
        });
        Test("total expanded payload bound", delegate {
            byte[] large = new byte[4 * 1024 * 1024]; var lines = new StringBuilder(FileLine("res://scripts/test.gdc", "scripts/000.gdc", script));
            for (int i = 1; i <= 9; i++) lines.Append("\n" + FileLine("res://scripts/test" + i + ".gdc", "scripts/" + i.ToString("D3") + ".gdc", large));
            Zip(Manifest(lines.ToString()), delegate(ZipArchive z) { for(int i=1;i<=9;i++) Entry(z,"scripts/"+i.ToString("D3")+".gdc",large); }); Reject();
        });
        Test("file count bound", delegate {
            var lines = new StringBuilder(FileLine("res://scripts/test.gdc", "scripts/000.gdc", script));
            for (int i = 1; i <= 256; i++) lines.Append("\n" + FileLine("res://scripts/test" + i + ".gdc", "scripts/" + i.ToString("D3") + ".gdc", script));
            Zip(Manifest(lines.ToString()), delegate(ZipArchive z) { for(int i=1;i<=256;i++) Entry(z,"scripts/"+i.ToString("D3")+".gdc",script); }); Reject();
        });
        Test("changed baseline blocks destructive recovery", delegate {
            Zip(ValidManifest(), null); string dir = MakeVanillaFixture(); string pck = Path.Combine(dir, Core.PckName);
            Core.Install(dir, true, delegate(string s) { }); File.Delete(ZipPath);
            using (var fs = new FileStream(pck, FileMode.Open, FileAccess.Write)) { fs.Position = 128; fs.WriteByte(99); }
            string hash = Core.Sha256(pck); bool refused = false; try { Core.Uninstall(dir, delegate(string s) { }); } catch { refused = true; }
            Check(refused && Core.Sha256(pck) == hash && File.Exists(Path.Combine(dir,Core.ResName)), "mismatched base was modified or recovery evidence deleted");
        });
        Test("missing package with legacy backup only disables CanUninstall and explains requirement", delegate {
            string dir = MakeVanillaFixture();
            File.Copy(Path.Combine(dir, Core.PckName), Path.Combine(dir, Core.BakName));
            var st = Core.Detect(dir);
            Check(st.HasLegacy && !st.HasRestore && !st.CanUninstall, "legacy backup without payload must not advertise CanUninstall=true");
            Check(st.Note.Contains(Core.PayloadName) && !st.Note.Contains("can still be used"), "Detect note still claims legacy backup can be used without payload: " + st.Note);
            FileNotFoundException fnf = null;
            try { Core.Uninstall(dir, delegate(string s) { }); } catch (FileNotFoundException ex) { fnf = ex; }
            Check(fnf != null && fnf.Message.Contains(Core.PayloadName), "missing-payload legacy uninstall masked FileNotFoundException as mismatch");
        });
        Test("legacy backup mismatch rejected without --force and skipped cleanly with --force", delegate {
            Zip(ValidManifest(), null); string dir = MakeVanillaFixture();
            string pck = Path.Combine(dir, Core.PckName), bak = Path.Combine(dir, Core.BakName);
            File.Copy(pck, bak);
            string before = Core.Sha256(pck), bakBefore = Core.Sha256(bak);
            string err = "";
            try { Core.Install(dir, false, delegate(string s) { }); } catch (InvalidDataException ex) { err = ex.Message; }
            Check(err.Contains("Cannot match the current PCK") && Core.Sha256(pck) == before, "non-force install with mismatched legacy backup was not rejected cleanly");
            var log = new StringBuilder();
            Core.Install(dir, true, delegate(string s) { log.AppendLine(s); });
            Check(Core.Sha256(pck) != before && Core.Sha256(bak) == bakBefore, "--force install did not bypass unmatched legacy backup safely");
            Check(!log.ToString().Contains("can be deleted"), "force install suggested deleting an unmatched backup");
            File.Delete(ZipPath);
            log.Clear();
            Core.Uninstall(dir, delegate(string s) { log.AppendLine(s); });
            Check(Core.Sha256(pck) == before, "post-force uninstall did not restore exact pre-install baseline");
            Check(!log.ToString().Contains("Reverted to vanilla"), "force uninstall described a custom baseline as vanilla");
        });
        Test("F4 TOCTOU external PCK mutation during uninstall or upgrade preserves file and restore record", delegate {
            foreach (bool upgrade in new[] { false, true }) {
                Zip(ValidManifest(), null);
                string dir = MakeVanillaFixture(), pck = Path.Combine(dir, Core.PckName), res = Path.Combine(dir, Core.ResName);
                Core.Install(dir, true, delegate(string s) { });
                long installedLen = new FileInfo(pck).Length;
                string recordHash = Core.Sha256(res);
                byte[] changed = File.ReadAllBytes(pck);
                changed[96] ^= 1;
                string changedHash = Hash(changed);
                bool mutated = false;
                Action<string> report = delegate(string s) {
                    if (!mutated && (s.StartsWith("Restoring vanilla") || s.StartsWith("[1/4] Reverting"))) {
                        File.WriteAllBytes(pck, changed);
                        mutated = true;
                    }
                };
                bool rejected = false;
                try {
                    if (upgrade) Core.Install(dir, false, report);
                    else Core.Uninstall(dir, report);
                } catch { rejected = true; }
                Check(mutated && rejected, (upgrade ? "upgrade" : "uninstall") + " did not reject PCK modified before exclusive restore");
                Check(new FileInfo(pck).Length == installedLen && Core.Sha256(pck) == changedHash, (upgrade ? "upgrade" : "uninstall") + " modified externally changed PCK");
                Check(File.Exists(res) && Core.Sha256(res) == recordHash, (upgrade ? "upgrade" : "uninstall") + " changed restore record despite rejected restore");
            }
        });
        Test("F4 valid payload does not hide a changed baseline or unreadable record", delegate {
            Zip(ValidManifest(), null);
            string dir = MakeVanillaFixture(), pck = Path.Combine(dir, Core.PckName), res = Path.Combine(dir, Core.ResName);
            Core.Install(dir, true, delegate(string s) { });
            var valid = Core.Detect(dir);
            Check(valid.CanUninstall && valid.RestoreStatus == Core.RestoreState.Valid, "valid install is not restorable");
            using (var fs = File.OpenWrite(pck)) { fs.Position = 96; fs.WriteByte(1); }
            var changed = Core.Detect(dir);
            Check(!changed.CanUninstall && changed.RestoreStatus == Core.RestoreState.Mismatch && changed.Note.Contains("does not match"), "same-length baseline change was marked restorable");
            string before = Core.Sha256(pck), record = Core.Sha256(res);
            bool rejected = false;
            try { Core.Install(dir, true, delegate(string s) { }); } catch (InvalidDataException) { rejected = true; }
            Check(rejected && Core.Sha256(pck) == before && Core.Sha256(res) == record, "--force replaced a mismatched restore record");
            File.WriteAllText(res, "broken");
            var broken = Core.Detect(dir);
            Check(!broken.CanUninstall && broken.RestoreStatus == Core.RestoreState.Unreadable && broken.Note.Contains("unreadable"), "broken record was not reported");
            File.Move(res, Path.Combine(dir, Core.BakName));
            var legacy = Core.Detect(dir);
            Check(!legacy.CanUninstall && legacy.Note.Contains("matching"), "unverified legacy backup was marked usable");
        });
        Test("F4 v1 records with a base hash reject changed bytes before truncation", delegate {
            Zip(ValidManifest(), null);
            string dir = MakeVanillaFixture(), pck = Path.Combine(dir, Core.PckName), res = Path.Combine(dir, Core.ResName);
            Core.Install(dir, true, delegate(string s) { });
            using (var fs = File.OpenWrite(res)) { fs.Position = 4; fs.WriteByte(1); } // v1 uses the same entry layout
            using (var fs = File.OpenWrite(pck)) { fs.Position = 96; fs.WriteByte(1); }
            string before = Core.Sha256(pck), record = Core.Sha256(res);
            bool rejected = false;
            try { Core.Uninstall(dir, delegate(string s) { }); } catch { rejected = true; }
            Check(rejected && File.Exists(res) && Core.Sha256(res) == record && Core.Sha256(pck) == before, "v1 recovery changed a mismatched PCK or its record");
        });
        Test("F4 v1 without a fingerprint rejects corrupt original offsets and changed scripts", delegate {
            foreach (bool badOffset in new[] { true, false }) {
                string dir = MakeInstalledFixture();
                using (var fs = File.OpenWrite(Path.Combine(dir, badOffset ? Core.ResName : Core.PckName))) {
                    fs.Position = badOffset ? fs.Length - 64 + 1 : 128;
                    fs.WriteByte(1);
                }
                ExpectRecoveryRefusal(dir, badOffset ? "out-of-bounds v1 offset" : "changed original script");
            }
        });
        Test("F4 v2 rejects a replacement mod at the same index", delegate {
            Zip(ValidManifest(), null);
            string dir = MakeVanillaFixture(), pck = Path.Combine(dir, Core.PckName);
            long original = new FileInfo(pck).Length;
            Core.Install(dir, true, delegate(string s) { });
            byte[] other = Encoding.UTF8.GetBytes("different mod");
            using (var fs = File.Open(pck, FileMode.Open, FileAccess.ReadWrite))
            using (var bw = new BinaryWriter(fs)) using (var md5 = MD5.Create()) {
                var entry = Core.ReadIndex(fs).Entries["scripts/test.gdc"];
                fs.Position = original; bw.Write(other); fs.SetLength(fs.Position);
                fs.Position = entry.FieldPos; bw.Write(original); bw.Write((long)other.Length); bw.Write(md5.ComputeHash(other));
            }
            ExpectRecoveryRefusal(dir, "foreign index at recorded target");
        });
        Test("F4 v2 accepts interrupted index writes in either direction and rejects unrelated fields", delegate {
            Zip(ValidManifest(), null);
            foreach (int mode in new[] { 0, 1, 2, 3 }) {
                string dir = MakeVanillaFixture(), pck = Path.Combine(dir, Core.PckName);
                byte[] original = File.ReadAllBytes(pck);
                Core.Install(dir, true, delegate(string s) { });
                byte[] patched = File.ReadAllBytes(pck);
                int field;
                using (var fs = File.OpenRead(pck)) field = (int)Core.ReadIndex(fs).Entries["scripts/test.gdc"].FieldPos;
                if (mode == 0) Array.Copy(original, field + 19, patched, field + 19, 13);
                if (mode == 1) Array.Copy(original, field, patched, field, 19);
                if (mode == 2) patched[field + 20] ^= 1;
                if (mode == 3) Array.Copy(original, field, patched, field, 32);
                File.WriteAllBytes(pck, patched);
                if (mode == 2) ExpectRecoveryRefusal(dir, "unrelated index byte");
                else {
                    Core.Uninstall(dir, delegate(string s) { });
                    Check(Core.Sha256(pck) == Hash(original), "interrupted index was not restored, mode " + mode);
                }
            }
        });
        Test("F4 partial append with original index requires a matching prefix", delegate {
            foreach (int mode in new[] { 0, 1, 2 }) {
                Zip(ValidManifest(), null);
                string dir = MakeVanillaFixture(), pck = Path.Combine(dir, Core.PckName);
                byte[] original = File.ReadAllBytes(pck);
                Core.Install(dir, true, delegate(string s) { });
                File.WriteAllBytes(pck, original);
                using (var fs = new FileStream(pck, FileMode.Append, FileAccess.Write)) {
                    fs.Write(script, 0, 12); fs.WriteByte(mode == 1 ? (byte)0 : script[12]);
                }
                if (mode == 2) File.Delete(ZipPath);
                if (mode == 0) {
                    Core.Uninstall(dir, delegate(string s) { });
                    Check(Core.Sha256(pck) == Hash(original), "verified interrupted append was not restored");
                }
                else ExpectRecoveryRefusal(dir, "ambiguous partial append");
            }
        });
        Test("F4 partial append with a completed index rejects a known prefix mismatch", delegate {
            Zip(ValidManifest(), null);
            string dir = MakeVanillaFixture(), pck = Path.Combine(dir, Core.PckName);
            long original = new FileInfo(pck).Length;
            Core.Install(dir, true, delegate(string s) { });
            using (var fs = File.OpenWrite(pck)) {
                fs.SetLength(original + 13);
                fs.Position = original; fs.WriteByte(0);
            }
            ExpectRecoveryRefusal(dir, "partial script contradicts matching payload");
        });
        Test("F4 empty v1 records cannot truncate a matching-length PCK", delegate {
            string dir = MakeVanillaFixture(), pck = Path.Combine(dir, Core.PckName), res = Path.Combine(dir, Core.ResName);
            string before = Core.Sha256(pck);
            using (var writer = new BinaryWriter(File.Create(res))) {
                writer.Write(0x3852504Du); writer.Write(1u); writer.Write(40L); writer.Write(new FileInfo(pck).Length);
                writer.Write(""); writer.Write(Core.GameVersion); writer.Write("overtime-1.6"); writer.Write(0);
            }
            bool rejected = false;
            try { Core.Uninstall(dir, delegate(string s) { }); } catch { rejected = true; }
            Check(rejected && Core.Sha256(pck) == before && File.Exists(res), "empty v1 record truncated a PCK");
        });
        Test("F4 a busy restore record stops both operations before changing the PCK", delegate {
            Zip(ValidManifest(), null);
            foreach (bool upgrade in new[] { false, true }) {
                string dir = MakeVanillaFixture(), pck = Path.Combine(dir, Core.PckName), res = Path.Combine(dir, Core.ResName);
                Core.Install(dir, true, delegate(string s) { });
                string before = Core.Sha256(pck), record = Core.Sha256(res);
                bool busy = false;
                using (var reader = File.OpenRead(res)) {
                    try {
                        if (upgrade) Core.Install(dir, true, delegate(string s) { });
                        else Core.Uninstall(dir, delegate(string s) { });
                    } catch (IOException) { busy = true; }
                }
                Check(busy && Core.Sha256(pck) == before && Core.Sha256(res) == record, "busy record left the installation half restored");
                Core.Uninstall(dir, delegate(string s) { });
                Check(!File.Exists(res), "could not retry after closing the record");
            }
        });
        Test("F4 restore callback cannot replace the record used for recovery", delegate {
            Zip(ValidManifest(), null);
            string dir = MakeVanillaFixture(), pck = Path.Combine(dir, Core.PckName), res = Path.Combine(dir, Core.ResName);
            Core.Install(dir, true, delegate(string s) { });
            string before = Core.Sha256(pck);
            bool replaced = false, rejected = false;
            try { Core.Uninstall(dir, delegate(string s) {
                if (s.StartsWith("Restoring vanilla")) { File.WriteAllText(res, "changed"); replaced = true; }
            }); } catch { rejected = true; }
            Check(replaced && rejected && Core.Sha256(pck) == before && File.Exists(res) && File.ReadAllText(res) == "changed", "recovery used or deleted a replaced record");
        });
        Test("F4 cleanup preserves a conflicting restore record", delegate {
            string path = Path.Combine(MakeVanillaFixture(), Core.ResName);
            File.WriteAllText(path, "replacement");
            string fingerprint = Core.Sha256(path);
            bool rejected = false;
            try {
                typeof(Core).GetMethod("RetireRestore", BindingFlags.Static | BindingFlags.NonPublic)
                    .Invoke(null, new object[] { path, Hash(Encoding.UTF8.GetBytes("original")) });
            } catch (TargetInvocationException ex) { rejected = ex.InnerException is IOException; }
            Check(rejected && File.Exists(path) && Core.Sha256(path) == fingerprint, "cleanup discarded the replacement");
        });
        Test("F4 exclusive PCK lock covers the verified baseline through patch verification", delegate {
            Zip(ValidManifest(), null);
            string dir = MakeVanillaFixture(), pck = Path.Combine(dir, Core.PckName);
            string baseline = Core.Sha256(pck);
            int blocked = 0;
            Core.Install(dir, true, delegate(string s) {
                if (s.StartsWith("[3/4]") || s.StartsWith("[4/4]")) {
                    try { using (var writer = File.OpenWrite(pck)) { writer.Position = 96; writer.WriteByte(1); } }
                    catch (IOException) { blocked++; }
                }
            });
            Check(blocked == 2, "a writer could change the verified PCK during installation");
            Core.Uninstall(dir, delegate(string s) { });
            Check(Core.Sha256(pck) == baseline, "exclusive install roundtrip did not recover the original baseline");
        });
        Test("F4 Detect classifies valid, unreadable, and mismatched restore records distinctly", delegate {
            Zip(ValidManifest(), null);
            string dir = MakeVanillaFixture(), pck = Path.Combine(dir, Core.PckName), res = Path.Combine(dir, Core.ResName);
            Core.Install(dir, true, delegate(string s) { });
            File.Delete(ZipPath);
            var stValid = Core.Detect(dir);
            Check(stValid.RestoreStatus == Core.RestoreState.Valid && stValid.CanUninstall && stValid.Kind == Core.Kind.RestorableInstalled, "valid restore record was not classified as Valid");
            byte[] savedRes = File.ReadAllBytes(res);
            using (var fs = new FileStream(pck, FileMode.Open, FileAccess.Write)) { fs.Position = 96; fs.WriteByte(0x5A); }
            var stMismatch = Core.Detect(dir);
            Check(stMismatch.RestoreStatus == Core.RestoreState.Mismatch && !stMismatch.CanUninstall && stMismatch.Note.Contains("does not match"), "mismatched restore record was not classified as Mismatch: " + stMismatch.Note);
            File.WriteAllText(res, "corrupt-record");
            var stUnreadable = Core.Detect(dir);
            Check(stUnreadable.RestoreStatus == Core.RestoreState.Unreadable && !stUnreadable.CanUninstall && stUnreadable.Note.Contains("unreadable"), "corrupt restore record was not classified as Unreadable: " + stUnreadable.Note);
            File.WriteAllBytes(res, savedRes);
        });
        Console.WriteLine("RESULT failures=" + failures);
        return failures == 0 ? 0 : 1;
    }
}
