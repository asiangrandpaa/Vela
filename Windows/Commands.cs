using System;
using System.Collections.Generic;
using System.Text.RegularExpressions;

namespace Vela {
    enum Kind { App, Web, Key, Point, Click, Type, Note, Window, Scroll }
    sealed class Step {
        internal readonly Kind Kind;
        internal readonly string Value;
        internal Step(Kind kind, string value) { Kind = kind; Value = value; }
    }

    sealed class Plan {
        internal readonly List<Step> Steps = new List<Step>();
        internal bool Guidance;
        internal string Source;
        internal static Plan Proposal(string text, bool offline) {
            var plan = Commands.Parse(text);
            if (plan == null || plan.Guidance || plan.Steps.Count > 4 || text.Length > 500)
                throw new InvalidOperationException("No valid local suggestion.");
            plan.Check(offline);
            return plan;
        }
        internal void Check(bool offline) {
            if (offline && Steps.Exists(s => s.Kind == Kind.Web))
                throw new InvalidOperationException("Offline. Websites and searches are unavailable. No steps started.");
            if (Steps.FindIndex(s => s.Kind == Kind.Web) >= 0 && Steps.FindIndex(s => s.Kind == Kind.Web) != Steps.Count-1)
                throw new InvalidOperationException("Put websites last.");
        }
    }

    static class Commands {
        internal static readonly Dictionary<string,string> Keys = new Dictionary<string,string> {
            {"new tab","^t"}, {"new window","^n"}, {"find","^f"}, {"copy","^c"},
            {"select all","^a"}, {"address bar","^l"}, {"next tab","^{TAB}"},
            {"previous tab","^+{TAB}"}, {"go back","%{LEFT}"}, {"go forward","%{RIGHT}"},
            {"zoom in","^{ADD}"}, {"zoom out","^{SUBTRACT}"}, {"tab","{TAB}"},
            {"escape","{ESC}"}, {"page down","{PGDN}"}, {"page up","{PGUP}"}
        };
        static readonly Dictionary<string,string> Hindi = new Dictionary<string,string> {
            {"naya tab kholo","new tab"}, {"नया टैब खोलो","new tab"}, {"new tab kholo","new tab"},
            {"neeche scroll karo","scroll down"}, {"niche scroll karo","scroll down"},
            {"नीचे स्क्रॉल करो","scroll down"}, {"scroll down karo","scroll down"},
            {"upar scroll karo","scroll up"}, {"ऊपर स्क्रॉल करो","scroll up"},
            {"scroll up karo","scroll up"}, {"ispe click karo","click it"}, {"इस पर क्लिक करो","click it"},
            {"window center karo","center window"}, {"peeche jao","go back"}
        };
        static readonly Regex Join = new Regex(
            @"[,.।]?\s+(?:(?:(?:and\s+)?then|(?:aur +)?phir|fir|(?:और +)?फिर|उसके बाद|uske baad),?\s+|followed by\s+|and\s+(?=(?:open|launch|press|click|scroll|type|write|search for|show me|go to|new tab|new window)\b))",
            RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
        static string Prefix(string raw) {
            return Regex.Replace(raw.Trim(), @"(?i)^(?:(?:hey,? +)?vela,? +|(?:can|could|would) you +|please,? +|now,? +|वेला,? +|कृपया +|zara +|अब +)+", "");
        }
        internal static string Control(string raw) {
            switch (Prefix(raw).TrimEnd('.', '!', '?', '।').ToLowerInvariant()) {
                case "stop": case "cancel": case "ruk jao": case "ruko": case "रुक जाओ": case "रुको": return "stop";
                case "clear": case "clear note": case "clear the note": case "clear pointer":
                case "clear the pointer": case "hata do": case "हटा दो": return "clear";
                case "mute": case "stop listening": case "mic band karo": case "माइक बंद करो": return "mute";
                default: return "";
            }
        }

        internal static Plan Parse(string raw) {
            if (String.IsNullOrWhiteSpace(raw) || raw.Length > 4096 || Regex.IsMatch(raw, @"[\p{Cc}\p{Zl}\p{Zp}]"))
                throw new InvalidOperationException("Use a short, single-line command.");
            var plan = new Plan { Source = raw };
            string rest = Prefix(raw);
            var question = Regex.Match(rest, @"(?i)^(?:how (?:do|can|should|would) i|how to|show me how to|tell me how to|guide me to|teach me to) +");
            plan.Guidance = question.Success;
            rest = rest.Substring(question.Length);
            while (rest.Length > 0) {
                if (plan.Steps.Count == 8) throw new InvalidOperationException("Use eight or fewer steps.");
                rest = Prefix(rest);
                var literal = Regex.Match(rest, @"(?i)^(type karo|टाइप करो|लिखो|likho|type|write|dictate|note karo|नोट लिखो|note|show note|add a note|search karo|सर्च करो|search (?:the )?web for|search for|web search|search|google)[:,]? +(.+)$");
                if (literal.Success) {
                    string body = literal.Groups[2].Value;
                    string verb = literal.Groups[1].Value.ToLowerInvariant();
                    if (body.Length > 1024) throw new InvalidOperationException("Use a shorter request.");
                    if (verb.Contains("note") || verb.Contains("नोट")) plan.Steps.Add(new Step(Kind.Note,body));
                    else if (verb.Contains("search") || verb.StartsWith("सर्च") || verb == "google")
                        plan.Steps.Add(new Step(Kind.Web,"https://www.google.com/search?q=" + Uri.EscapeDataString(body)));
                    else plan.Steps.Add(new Step(Kind.Type,body));
                    break;
                }
                var split = Join.Match(rest);
                var part = Single((split.Success ? rest.Substring(0,split.Index) : rest).Trim());
                if (part == null) {
                    if (plan.Guidance) throw new InvalidOperationException("Try “How do I open a new tab?” or “Show me File”.");
                    return null;
                }
                plan.Steps.Add(part);
                rest = split.Success ? rest.Substring(split.Index + split.Length) : "";
            }
            if (plan.Steps.Count == 0) throw new InvalidOperationException("Say a command.");
            return plan;
        }

        static Step Single(string part) {
            part = part.TrimEnd('.', '?', '!', '।').Replace(", ", " ");
            string translated;
            if (Hindi.TryGetValue(part.ToLowerInvariant(), out translated)) part = translated;
            var hindi = Regex.Match(part, @"(?i)^(.+?)(?: (?:pe|par|पे|पर|को|ko))? (kholo|khol do|खोलो|खोल दो|dikhao|दिखाओ|click karo|क्लिक करो)$");
            if (hindi.Success) {
                string verb = hindi.Groups[2].Value.ToLowerInvariant();
                string name = hindi.Groups[1].Value.Replace("फ़ाइल","File").Replace("फाइल","File").Replace("नोटपैड","Notepad").Replace("कैलकुलेटर","Calculator");
                part = (verb == "dikhao" || verb == "दिखाओ" ? "show me " : verb.EndsWith("karo") || verb.EndsWith("करो") ? "click " : "open ") + name;
            }
            string key = Regex.Replace(part.ToLowerInvariant(), @"^(?:press |hit |open (?:a )?(?=new (?:tab|window)$))", "");
            if (key == "ctrl t" || key == "control t") key = "new tab";
            if (Keys.ContainsKey(key)) return new Step(Kind.Key,key);
            if (Regex.IsMatch(part,@"(?i)^(press|hit|unlock|log in|sign in|enter password)\b"))
                throw new InvalidOperationException("Use that key or authenticate yourself.");
            var m = Regex.Match(part,@"(?i)^(?:scroll|swipe) (up|down|left|right)$");
            if (m.Success) return new Step(Kind.Scroll,m.Groups[1].Value.ToLowerInvariant());
            m = Regex.Match(part,@"(?i)^(center|minimize|maximize|restore)(?: (?:the )?window)?$");
            if (m.Success) return new Step(Kind.Window,m.Groups[1].Value.ToLowerInvariant());
            m = Regex.Match(part,@"(?i)^(click(?: on)?|tap|point to|where is|show me|find|circle) +(.+)$");
            if (m.Success) {
                string verb = m.Groups[1].Value.ToLowerInvariant();
                return new Step(verb.StartsWith("click") || verb == "tap" ? Kind.Click : Kind.Point,m.Groups[2].Value.Trim());
            }
            m = Regex.Match(part,@"(?i)^(?:open|launch|switch to|go to|visit) +(.+)$");
            if (!m.Success) return null;
            string value = m.Groups[1].Value.Trim();
            if (value.Contains(".") || value.Contains(":")) {
                Uri uri;
                if (Regex.IsMatch(value, @"[\s\\]") || !Uri.TryCreate(value.Contains("://") ? value : "https://"+value, UriKind.Absolute, out uri)
                    || (uri.Scheme != "http" && uri.Scheme != "https") || uri.UserInfo != "" || !uri.Host.Contains("."))
                    throw new InvalidOperationException("Use an ordinary website without credentials.");
                return new Step(Kind.Web,uri.AbsoluteUri);
            }
            if (!Regex.IsMatch(value,@"^[\p{L}\p{N} +_-]{1,80}$")) throw new InvalidOperationException("Use an app name.");
            return new Step(Kind.App,value);
        }

        internal static string Guide(Step step) {
            if (step.Kind == Kind.Key) return "Press " + Keys[step.Value].Replace("^+","Ctrl + Shift + ").Replace("^","Ctrl + ").Replace("%","Alt + ").Replace("{","").Replace("}","").ToUpperInvariant() + " in the front app.";
            if (step.Kind == Kind.App) return "Press the Windows key, type " + step.Value + ", then press Enter.";
            if (step.Kind == Kind.Scroll) return "Use the mouse wheel or trackpad to scroll " + step.Value + ".";
            return "Use “Show me” followed by a visible label.";
        }
    }
}
