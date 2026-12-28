using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Automation;
using System.Windows.Forms;

namespace Vela {
    static class Native {
        internal static readonly int OwnId = Process.GetCurrentProcess().Id;
        [DllImport("user32.dll")] internal static extern bool SetProcessDPIAware();
        [DllImport("user32.dll")] internal static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] internal static extern bool SetForegroundWindow(IntPtr handle);
        [DllImport("user32.dll")] internal static extern uint GetWindowThreadProcessId(IntPtr handle, out int pid);
        [DllImport("user32.dll")] internal static extern bool RegisterHotKey(IntPtr handle, int id, uint modifiers, uint key);
        [DllImport("user32.dll")] internal static extern bool UnregisterHotKey(IntPtr handle, int id);
        [DllImport("user32.dll")] internal static extern short GetAsyncKeyState(int key);
        [DllImport("user32.dll")] internal static extern bool ShowWindow(IntPtr handle,int mode);
        [DllImport("user32.dll")] internal static extern bool SetWindowPos(IntPtr handle, IntPtr after, int x, int y, int w, int h, uint flags);
        [DllImport("user32.dll")] internal static extern bool GetWindowRect(IntPtr handle,out Rect rect);
        [DllImport("user32.dll")] internal static extern IntPtr WindowFromPoint(Point point);
        [DllImport("user32.dll")] internal static extern IntPtr GetAncestor(IntPtr handle, uint flags);
        [DllImport("user32.dll")] internal static extern void mouse_event(uint flags,uint x,uint y,int data,UIntPtr extra);
        [DllImport("user32.dll")] static extern uint SendInput(uint n,[In] Input[] inputs,int size);
        [StructLayout(LayoutKind.Sequential)] internal struct Rect { public int Left,Top,Right,Bottom; }
        // This project targets x64. INPUT stores a 32-byte union at offset 8.
        [StructLayout(LayoutKind.Explicit,Size=40)] struct Input {
            [FieldOffset(0)] public uint type;
            [FieldOffset(10)] public ushort scan;
            [FieldOffset(12)] public uint flags;
        }
        internal static void Unicode(char ch) {
            Input[] keys = { new Input { type=1, scan=ch, flags=4 }, new Input {type=1, scan=ch,flags=6} };
            if (SendInput(2,keys,40) != 2) throw new InvalidOperationException("Windows blocked typing.");
        }
        internal static int ProcessId(IntPtr window) {
            int id;
            GetWindowThreadProcessId(window,out id);
            return id;
        }
    }

    sealed class Desktop {
#if WORKFLOW_CHECKS
        internal readonly List<string> CapturedKeys = new List<string>();
#endif
        internal Action<Point> PointTo;
        internal Action<string> Pin;
        internal Action<string> Progress;
        internal Func<bool> Offline;
        internal IntPtr Target;
        internal int Delay = 360;
#if WORKFLOW_CHECKS
        internal void Forget() {}
#else
        IntPtr pointedWindow;
        string pointedLabel;
        Point pointedAt;
        DateTime pointedUntil;
        internal void Forget() { pointedLabel = null; }
#endif

        static readonly Dictionary<string,string> Apps = new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase) {
            {"Notepad","notepad.exe"}, {"Calculator","calc.exe"}, {"Paint","mspaint.exe"},
            {"File Explorer","explorer.exe"}, {"Explorer","explorer.exe"},
            {"Edge",@"Microsoft\Edge\Application\msedge.exe"}, {"Microsoft Edge",@"Microsoft\Edge\Application\msedge.exe"},
            {"Chrome",@"Google\Chrome\Application\chrome.exe"}, {"Google Chrome",@"Google\Chrome\Application\chrome.exe"},
            {"Firefox",@"Mozilla Firefox\firefox.exe"}
        };
        internal static string AppPath(string name) {
            string filename;
            if (!Apps.TryGetValue(name,out filename)) throw new InvalidOperationException("Try Notepad, Calculator, Paint, File Explorer, Edge, Chrome or Firefox.");
            if (filename == "explorer.exe") return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),filename);
            if (!filename.Contains(@"\")) return Path.Combine(Environment.SystemDirectory,filename);
            foreach (var baseDir in new[]{Environment.SpecialFolder.ProgramFiles,Environment.SpecialFolder.ProgramFilesX86}) {
                string path = Path.Combine(Environment.GetFolderPath(baseDir),filename);
                if (File.Exists(path)) return path;
            }
            throw new InvalidOperationException("That browser is not in Program Files.");
        }

        static readonly Regex Protected = new Regex(@"(?i)^(?:cmd|conhost|windowsTerminal|powershell(?:_ise)?|pwsh|regedit|taskmgr|systemsettings|credentialuibroker|keepass.*|1password|bitwarden|consent|logonui|winlogon|mmc|runas|wscript|cscript|mintty|bash|wsl|vela)$");
        internal static bool Sensitive(string text) {
            return Regex.IsMatch(text ?? "",@"(?i)\b(delete|remove|erase|trash|discard|empty|send|post|share|publish|buy|purchase|order|pay|transfer|subscribe|sign|log in|login|unlock|password|pin|passcode|approve|confirm|grant|allow|authorize|accept|agree|submit|install|run|execute|save|ok)\b|भेजें|हटाएँ|पासवर्ड");
        }
        static void Check(IntPtr window, CancellationToken cancel) {
            cancel.ThrowIfCancellationRequested();
            if (window == IntPtr.Zero || Native.GetForegroundWindow() != window)
                throw new InvalidOperationException("The front window changed. Stopped.");
            int id = Native.ProcessId(window);
            if (id <= 0 || id == Native.OwnId)
                throw new InvalidOperationException("Use your mouse and keyboard for this window.");
            using (var process = Process.GetProcessById(id)) {
                if (Protected.IsMatch(process.ProcessName))
                    throw new InvalidOperationException("Use your mouse and keyboard for this window.");
            }
            var focus = AutomationElement.FocusedElement;
            if (focus == null || focus.Current.IsPassword || focus.Current.ProcessId != id)
                throw new InvalidOperationException("Focus a non-private control in the target window.");
        }

        static Point Center(AutomationElement node) {
            var area = node.Current.BoundingRectangle;
            if (area.IsEmpty || area.Width < 1 || area.Height < 1) throw new InvalidOperationException("That control is hidden.");
            return new Point((int)(area.X+area.Width/2),(int)(area.Y+area.Height/2));
        }

        static AutomationElement Find(IntPtr window, string label, CancellationToken cancel) {
            var match = (AutomationElement)null;
            var queue = new Queue<AutomationElement>();
            queue.Enqueue(AutomationElement.FromHandle(window));
            var walker = TreeWalker.ControlViewWalker;
            var clock = Stopwatch.StartNew();
            int visited=0;
            while (queue.Count > 0) {
                cancel.ThrowIfCancellationRequested();
                if (++visited > 650 || clock.ElapsedMilliseconds > 2200)
                    throw new InvalidOperationException("Too many controls. Focus a smaller window.");
                var item = queue.Dequeue();
                if (item.Current.IsPassword || item.Current.IsOffscreen) continue;
                if (String.Equals((item.Current.Name ?? "").Trim(),label,StringComparison.OrdinalIgnoreCase)) {
                    if (match != null) throw new InvalidOperationException("More than one match. Use a unique label.");
                    match = item;
                }
                for (var child = walker.GetFirstChild(item); child != null; child = walker.GetNextSibling(child)) {
                    if (queue.Count >= 650) throw new InvalidOperationException("Too many controls.");
                    queue.Enqueue(child);
                    cancel.ThrowIfCancellationRequested();
                }
            }
            if (match == null) throw new InvalidOperationException("No unique visible match for “"+label+"”.");
            return match;
        }

        internal async Task<string> Run(Plan plan, CancellationToken cancel) {
            plan.Check(Offline());
            if (plan.Guidance && plan.Steps.Count != 1) return "Ask about one step at a time.";
            string result = "";
            IntPtr window = Target;
            Point pointer = Cursor.Position;
            for (int index=0;index<plan.Steps.Count;index++) {
                var step = plan.Steps[index];
                if (index > 0) await Task.Delay(Delay,cancel);
                cancel.ThrowIfCancellationRequested();
                plan.Check(Offline());
                if (index>0 && pointer != Cursor.Position) throw new InvalidOperationException("Stopped when you moved the mouse.");
                if (plan.Guidance) return Commands.Guide(step);
                Progress("Step "+(index+1)+" of "+plan.Steps.Count+" · "+(plan.Guidance ? "Guidance" : step.Kind.ToString()));
                if (step.Kind == Kind.Note) { Pin(step.Value); result="Note pinned. Say “Clear” to dismiss."; continue; }
#if WORKFLOW_CHECKS
                if (step.Kind != Kind.Key) throw new Exception("Unexpected desktop action in a workflow test.");
                CapturedKeys.Add(Commands.Keys[step.Value]);
                continue;
#else
                if (step.Kind == Kind.App) {
                    var proc=Process.Start(new ProcessStartInfo(AppPath(step.Value)) {UseShellExecute=false});
                    result="Opened "+step.Value+".";
                    if (index+1 < plan.Steps.Count) {
                        for (int i=0;i<25 && Native.ProcessId(Native.GetForegroundWindow())!=proc.Id;i++) await Task.Delay(80,cancel);
                        window=Native.GetForegroundWindow();
                        if (Native.ProcessId(window)!=proc.Id) throw new InvalidOperationException("Focus the opened app, then continue.");
                        Target=window;
                    }
                    continue;
                }
                if (step.Kind == Kind.Web) {
                    if (index+1 != plan.Steps.Count) throw new InvalidOperationException("Put websites last.");
                    Process.Start(new ProcessStartInfo(step.Value) {UseShellExecute=true});
                    return "Opened "+new Uri(step.Value).Host+".";
                }
                if (index==0 && window!=IntPtr.Zero && Native.GetForegroundWindow()!=window) {
                    if (Native.ProcessId(Native.GetForegroundWindow()) != Native.OwnId)
                        throw new InvalidOperationException("Focus the target window first.");
                    Native.SetForegroundWindow(window);
                    await Task.Delay(130,cancel);
                }
                Check(window,cancel);
                switch (step.Kind) {
                    case Kind.Key:
                        SendKeys.SendWait(Commands.Keys[step.Value]);
                        result="Used "+step.Value+".";
                        break;
                    case Kind.Type:
                        var field=AutomationElement.FocusedElement;
                        if (field==null || field.Current.IsPassword || Sensitive(field.Current.Name) ||
                            (field.Current.ControlType!=ControlType.Edit && field.Current.ControlType!=ControlType.Document))
                            throw new InvalidOperationException("Click a non-private editable field first.");
                        foreach (var c in step.Value) {
                            Check(window,cancel);
                            if (Cursor.Position!=pointer || !Automation.Compare(field,AutomationElement.FocusedElement))
                                throw new InvalidOperationException("Focus or pointer changed. Stopped.");
                            Native.Unicode(c);
                            await Task.Delay(Math.Max(5,Delay/25),cancel);
                        }
                        result="Typed "+step.Value.Length+" characters.";
                        break;
                    case Kind.Scroll:
                        if (Native.GetAncestor(Native.WindowFromPoint(pointer),2)!=window) throw new InvalidOperationException("Move the pointer over the target first.");
                        bool horizontal = step.Value=="left" || step.Value=="right";
                        Native.mouse_event(horizontal ? 0x1000u : 0x800u,0,0,step.Value=="up" || step.Value=="right" ? 360 : -360,UIntPtr.Zero);
                        result="Scrolled "+step.Value+".";
                        break;
                    case Kind.Window:
                        if (step.Value=="center") {
                            Native.Rect r;
                            if (!Native.GetWindowRect(window,out r)) throw new InvalidOperationException("No movable window.");
                            var a=Screen.FromHandle(window).WorkingArea;
                            if (!Native.SetWindowPos(window,IntPtr.Zero,a.Left+(a.Width-r.Right+r.Left)/2,a.Top+(a.Height-r.Bottom+r.Top)/2,0,0,5))
                                throw new InvalidOperationException("Windows blocked this move.");
                        } else Native.ShowWindow(window,step.Value=="minimize" ? 6 : step.Value=="maximize" ? 3 : 9);
                        result="Window adjusted.";
                        break;
                    case Kind.Point:
                    case Kind.Click:
                        bool follow=Regex.IsMatch(step.Value,@"(?i)^(it|that|this one)$");
                        if (follow && (pointedLabel==null || pointedWindow!=window || DateTime.UtcNow>pointedUntil))
                            throw new InvalidOperationException("Show me a label in this window first.");
                        string label=follow ? pointedLabel : step.Value;
                        var node=await Task.Run(()=>Find(window,label,cancel),cancel);
                        Check(window,cancel);
                        var point=Center(node);
                        if (follow && (Math.Abs(point.X-pointedAt.X)>14 || Math.Abs(point.Y-pointedAt.Y)>14))
                            throw new InvalidOperationException("That control moved. Ask me to point again.");
                        if (step.Kind==Kind.Point || plan.Guidance) {
                            pointedAt=point; pointedWindow=window; pointedLabel=label;
                            pointedUntil=DateTime.UtcNow.AddSeconds(30);
                            PointTo(point);
                            result="Pointing to "+label+".";
                        } else {
                            object invoke;
                            if (Cursor.Position!=pointer || Sensitive(label) || node.Current.IsPassword || !node.Current.IsEnabled ||
                                !String.Equals(node.Current.Name,label,StringComparison.OrdinalIgnoreCase) ||
                                node.Current.ProcessId!=Native.ProcessId(window) ||
                                !node.TryGetCurrentPattern(InvokePattern.Pattern,out invoke))
                                throw new InvalidOperationException("Use your mouse to confirm this action.");
                            Check(window,cancel);
                            ((InvokePattern)invoke).Invoke();
                            Forget();
                            result="Invoked "+label+".";
                        }
                        break;
                }
#endif
            }
            return result;
        }
    }
}
