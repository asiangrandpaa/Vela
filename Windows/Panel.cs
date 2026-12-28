using System;
using System.Drawing;
using System.Linq;
using System.Net.NetworkInformation;
using System.Speech.Recognition;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly:System.Reflection.AssemblyTitle("Vela")]
[assembly:System.Reflection.AssemblyVersion("1.2.0.4")]
[assembly:System.Reflection.AssemblyProduct("Vela")]

namespace Vela {
    sealed class Overlay : Form {
        protected override bool ShowWithoutActivation { get { return true; } }
        protected override CreateParams CreateParams {
            get { var cp=base.CreateParams; cp.ExStyle |= 0x08000000 | 0x20 | 0x80; return cp; }
        }
        internal Overlay() {
            ShowInTaskbar=false;
            TopMost=true;
            FormBorderStyle=FormBorderStyle.None;
            StartPosition=FormStartPosition.Manual;
        }
    }

    sealed class Panel : Form {
        readonly Desktop desktop = new Desktop();
        readonly TextBox input = new TextBox();
        readonly Label status = new Label();
        readonly Label transcript = new Label();
        readonly Button mic = new Button();
        readonly Button run = new Button();
        readonly Button stop = new Button();
        readonly Button menu = new Button();
        readonly ContextMenuStrip options = new ContextMenuStrip();
        readonly System.Windows.Forms.Timer clock = new System.Windows.Forms.Timer();
        readonly Color orange = Color.FromArgb(255,136,73);
        readonly ToolStripMenuItem offline = new ToolStripMenuItem("Work offline");
        readonly ToolStripMenuItem ai = new ToolStripMenuItem("Use local Qwen3 4B for suggestions");
        readonly ToolStripMenuItem review = new ToolStripMenuItem("Review every spoken command");
        readonly ToolStripMenuItem continuous = new ToolStripMenuItem("Keep listening while working");
        SpeechRecognitionEngine speech;
        RecognizerInfo language;
        CancellationTokenSource pending;
        Overlay note,ring;
        Plan proposed;
        DateTime expires;
        string lastHeard="";
        bool escapeDown;
        DateTime lastEscape;
        bool registered;

        [STAThread] static void Main() {
            Native.SetProcessDPIAware();
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new Panel());
        }

        void SetupButton(Button button,string text,int x,int width,Action action) {
            button.Text=text;
            button.SetBounds(x,12,width,34);
            button.FlatStyle=FlatStyle.Flat;
            button.FlatAppearance.BorderSize=0;
            button.BackColor=Color.FromArgb(48,48,54);
            button.ForeColor=Color.White;
            button.Click+=delegate { action(); };
            Controls.Add(button);
        }
        static void CloseOverlay(ref Overlay overlay) {
            if (overlay!=null) overlay.Close();
            overlay=null;
        }
        void Clear() {
            CloseOverlay(ref note);
            CloseOverlay(ref ring);
            desktop.Forget();
        }
        void Pin(string text) {
            CloseOverlay(ref note);
            note = new Overlay {BackColor=BackColor,ForeColor=Color.White,Font=Font};
            var label=new Label {Text=text, UseMnemonic=false, AutoSize=true, MaximumSize=new Size(300,0), Padding=new Padding(14)};
            note.Controls.Add(label);
            note.ClientSize=label.PreferredSize;
            var area=Screen.FromControl(this).WorkingArea;
            note.Location=new Point(area.Right-note.Width-24,area.Bottom-note.Height-24);
            note.Show();
        }
        void PointTo(Point point) {
            CloseOverlay(ref ring);
            var mark = new Overlay {BackColor=Color.Magenta, TransparencyKey=Color.Magenta,ClientSize=new Size(56,56)};
            mark.Location=new Point(point.X-28,point.Y-28);
            mark.Paint+=(sender,args)=>{
                using (var pen=new Pen(orange,4)) args.Graphics.DrawEllipse(pen,4,4,48,48);
            };
            ring=mark;
            mark.Show();
            var timeout=new System.Windows.Forms.Timer {Interval=5000};
            timeout.Tick+=delegate {timeout.Dispose();if (ring==mark) CloseOverlay(ref ring);};
            timeout.Start();
        }
        internal Panel() {
            Text="Vela";
            Icon=System.Drawing.Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            FormBorderStyle=FormBorderStyle.FixedToolWindow;
            StartPosition=FormStartPosition.Manual;
            TopMost=true;
            AutoScaleMode=AutoScaleMode.None;
            Font=new Font("Segoe UI",10);
            BackColor=Color.FromArgb(28,28,33);
            ForeColor=Color.White;
            ClientSize=new Size(586,133);
            var area=Screen.FromPoint(Cursor.Position).WorkingArea;
            Location=new Point(area.Left+(area.Width-Width)/2,area.Top+14);
            SetupButton(menu,"Vela ▾",10,72,()=>options.Show(menu,0,menu.Height));
            menu.ForeColor=orange;
            input.SetBounds(94,17,258,28);
            input.AccessibleName="Ask Vela";
            input.MaxLength=4096;
            input.KeyDown+=(o,e)=>{if(e.KeyCode==Keys.Enter){e.SuppressKeyPress=true;Submit(input.Text,false,false);}};
            input.TextChanged+=delegate {if(proposed!=null) DismissReview(); if(input.TextLength>0) StopJob();};
            Controls.Add(input);
            SetupButton(mic,"Mic",362,58,ToggleMic);
            SetupButton(run,"Run",427,74,()=>Submit(input.Text,false,false));
            run.BackColor=orange; run.ForeColor=Color.Black;
            SetupButton(stop,"Stop",508,68,()=>Cancel("Stopped.",false));
            transcript.SetBounds(14,53,556,23);
            transcript.ForeColor=orange;
            transcript.AutoEllipsis=true; transcript.UseMnemonic=false;
            transcript.Click+=delegate {if(lastHeard.Length>0 && input.TextLength==0){StopJob();Mute();input.Text=lastHeard;input.Focus();}};
            status.SetBounds(14,78,556,50); status.UseMnemonic=false; status.AutoEllipsis=true;
            Controls.AddRange(new Control[]{transcript,status});
            status.Text="Try “Open Notepad” or “How do I open a new tab?”";
            desktop.Offline=()=>offline.Checked || !NetworkInterface.GetIsNetworkAvailable();
            desktop.Progress=s=>status.Text=s; desktop.Pin=Pin; desktop.PointTo=PointTo;
            foreach (var item in new[]{offline,ai,review,continuous}) {
                item.CheckOnClick=true;
                options.Items.Add(item);
            }
            continuous.Checked=true;
            offline.CheckedChanged+=delegate {Text=offline.Checked ? "Vela · Offline" : "Vela";};
            ai.CheckedChanged+=delegate {
                if (!ai.Checked) Cancel("Built-in commands only.",false);
                else status.Text="Unrecognized requests go to local Ollama at 127.0.0.1. Review before running.";
            };
            var languages = new ToolStripMenuItem("Installed speech languages");
            try {
                var installed=SpeechRecognitionEngine.InstalledRecognizers();
                language=installed.FirstOrDefault(r=>r.Culture.Name=="en-IN") ?? installed.FirstOrDefault();
                foreach(var info in installed) {
                    var entry=new ToolStripMenuItem(info.Description){Checked=info==language};
                    entry.Click+=delegate {
                        Mute(); language=info;
                        foreach(ToolStripMenuItem item in languages.DropDownItems) item.Checked=item==entry;
                    };
                    languages.DropDownItems.Add(entry);
                }
            } catch(Exception) {language=null;}
            languages.Enabled=language!=null;
            options.Items.Add(languages);
            var speeds=new ToolStripMenuItem("Action speed");
            speeds.DropDownItems.Add("Deliberate",null,delegate {desktop.Delay=700;});
            speeds.DropDownItems.Add("Balanced",null,delegate {desktop.Delay=360;});
            speeds.DropDownItems.Add("Fast",null,delegate {desktop.Delay=170;});
            options.Items.Add(speeds);
            options.Items.Add("Clear overlays",null,delegate {Clear();});
            options.Items.Add("Hide and mute",null,delegate {TogglePanel();});
            options.Items.Add("Quit Vela",null,delegate {Close();});
            KeyPreview=true;
            KeyDown+=(o,e)=>{if(e.Control && e.KeyCode==Keys.D){e.SuppressKeyPress=true;ToggleMic();}};
            clock.Interval=65;
            clock.Tick+=delegate {
                var front=Native.GetForegroundWindow();
                if (pending==null && proposed==null && front!=IntPtr.Zero && Native.ProcessId(front)!=Native.OwnId) desktop.Target=front;
                if (proposed!=null && DateTime.UtcNow>expires) Cancel("Suggestion expired.",true);
                bool down=(Native.GetAsyncKeyState(27)&0x8000)!=0;
                if (Visible && down && !escapeDown) {
                    if ((DateTime.UtcNow-lastEscape).TotalSeconds<1) Cancel("Stopped and muted.",true);
                    lastEscape=DateTime.UtcNow;
                }
                escapeDown=down;
            };
            Shown+=delegate {
                registered=Native.RegisterHotKey(Handle,1,0x4002,0x20);
                if (!registered) status.Text="Ctrl+Space unavailable. Use this window or its taskbar icon.";
                clock.Start();
            };
            SystemEvents.SessionSwitch+=OnSwitch;
            FormClosed+=delegate {
                SystemEvents.SessionSwitch-=OnSwitch;
                clock.Stop(); Cancel("",true);
                if (registered) Native.UnregisterHotKey(Handle,1);
            };
        }
        void OnSwitch(object sender,SessionSwitchEventArgs args) {
            if (args.Reason==SessionSwitchReason.SessionLock || args.Reason==SessionSwitchReason.SessionLogoff)
                BeginInvoke(new Action(()=>Cancel("Session locked.",true)));
        }
        protected override void WndProc(ref Message m) {
            if (m.Msg==0x312 && m.WParam.ToInt32()==1) { TogglePanel(); return; }
            base.WndProc(ref m);
        }
        void TogglePanel() {
            if (Visible) {
                if (!registered) {status.Text="Shortcut unavailable. Keep this window open.";return;}
                Cancel("Stopped.",true); Hide();
            } else {
                desktop.Target=Native.GetForegroundWindow();
                Show(); Activate(); input.Focus();
            }
        }
        void Mute() {
            var old=speech; speech=null;
            mic.Text="Mic";
            if(old!=null) {
                try {old.RecognizeAsyncCancel();} catch(InvalidOperationException) {}
                old.Dispose();
            }
        }
        void ToggleMic() {
            if(speech!=null){Mute();transcript.Text="Muted";return;}
            if(proposed!=null) return;
            if(language==null){status.Text="No local speech recognizer available. Type a request.";return;}
            try {
                var engine=new SpeechRecognitionEngine(language);
                speech=engine;
                var grammar=new DictationGrammar();
                grammar.Enabled=true;
                engine.LoadGrammar(grammar);
                engine.SetInputToDefaultAudioDevice();
                engine.SpeechHypothesized+=(o,e)=> {
                    if (speech!=engine) return;
                    transcript.Text="Listening · "+e.Result.Text;
                    if (Commands.Control(e.Result.Text)=="stop" && pending!=null) Cancel("Stopped.",false);
                };
                engine.SpeechRecognized+=(o,e)=> {
                    if (speech!=engine) return;
                    Submit(e.Result.Text,true,e.Result.Confidence<0.65);
                };
                engine.SpeechRecognitionRejected+=(o,e)=> {
                    if (speech!=engine) return;
                    if (e.Result!=null && !String.IsNullOrWhiteSpace(e.Result.Text)) Submit(e.Result.Text,true,true);
                    else status.Text="I didn’t catch that. Try again or type.";
                };
                engine.RecognizeCompleted+=(o,e)=> {
                    if (speech==engine) {Mute();transcript.Text="Speech ended.";}
                };
                engine.RecognizeAsync(RecognizeMode.Multiple);
                mic.Text="Mute"; transcript.Text="Listening · "+language.Culture.DisplayName;
            } catch(Exception) { Mute();status.Text="Local dictation unavailable. Check your microphone and installed speech language."; }
        }
        void DismissReview() { proposed=null; run.Text="Run"; }
        void StopJob() {
            if (pending!=null) pending.Cancel();
            pending=null;
        }
        void Cancel(string reason,bool mute) {
            StopJob();
            if (proposed!=null && input.Text==proposed.Source) input.Clear();
            DismissReview(); Clear();
            if (mute) Mute();
            status.Text=reason;
            transcript.Text=speech==null ? "" : "Listening";
        }
        async void Submit(string raw,bool spoken,bool uncertain) {
            raw=raw.Trim();
            if(raw.Length==0)return;
            var control=Commands.Control(raw);
            if(control!="") {
                if (!spoken) input.Clear();
                if(control=="mute"){Mute();transcript.Text="Muted";}
                else Cancel(control=="clear"?"Cleared.":"Stopped.",false);
                return;
            }
            if (spoken) {
                lastHeard=raw;
                transcript.Text=raw;
                if (input.TextLength>0) { Mute(); status.Text="Finish your typed draft first.";return; }
                if (!continuous.Checked || uncertain || review.Checked) Mute();
                if (uncertain || review.Checked) {
                    StopJob();input.Text=raw;status.Text="Review the words before running.";return;
                }
            }
            bool approved=proposed!=null && proposed.Source==raw && !spoken;
            if (approved) {
                var reviewPlan=proposed;
                var answer=MessageBox.Show(this,"Run these suggested actions?\n\n"+raw,
                    "Review local suggestion",MessageBoxButtons.YesNo,MessageBoxIcon.Question,MessageBoxDefaultButton.Button2);
                if (proposed!=reviewPlan) return;
                if (answer!=DialogResult.Yes || DateTime.UtcNow>expires) {Cancel("Suggestion dismissed.",true);return;}
            }
            Plan plan=approved ? proposed : null;
            DismissReview();
            input.Clear();
            StopJob();
            var current=new CancellationTokenSource();
            pending=current;
            var token=current.Token;
            try {
                if (plan==null) plan=Commands.Parse(raw);
                if (plan==null && ai.Checked && !approved) {
                    status.Text="Planning locally with Qwen3 4B…";
                    string reply=await Task.Run(()=>Planner.Suggest(raw,token),token);
                    token.ThrowIfCancellationRequested();
                    if (reply.StartsWith("HINT ")) {status.Text=reply.Substring(5);return;}
                    string suggestion=reply.Substring(7).Trim();
                    plan=Plan.Proposal(suggestion,desktop.Offline());
                    Mute();
                    pending=null;
                    input.Text=suggestion;
                    proposed=plan; expires=DateTime.UtcNow.AddMinutes(1);
                    run.Text="Approve";
                    status.Text="Review the Qwen suggestion. Approve to run, or Stop to cancel.";
                    return;
                }
                if(plan==null){status.Text="Try “Open Notepad”, “Show me File” or enable local suggestions.";return;}
                string result=await desktop.Run(plan,token);
                if(pending==current)status.Text=result;
            } catch(OperationCanceledException) {}
            catch(InvalidOperationException ex) {if(pending==current)status.Text=ex.Message;}
            catch(Exception) {if(pending==current)status.Text="Couldn’t complete that request. Check the target or local model.";}
            finally {if(pending==current)pending=null;current.Dispose();}
        }
    }
}
