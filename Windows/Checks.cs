using System;
using System.IO;
using System.Threading;
using System.Web.Script.Serialization;

namespace Vela {
    static class Checks {
        static int count;
        static void Check(bool ok,string name) {
            if (!ok) throw new Exception("Failed: "+name);
            count++;
        }
        static void Reject(Action action,string name) {
            try { action(); }
            catch(InvalidOperationException) {count++;return;}
            catch(InvalidDataException) {count++;return;}
            throw new Exception("Unexpected acceptance: "+name);
        }
        static void StepIs(string input,Kind kind,string value) {
            var p=Commands.Parse(input);
            Check(p!=null && p.Steps.Count==1 && p.Steps[0].Kind==kind && p.Steps[0].Value==value,input);
        }
        static string Run(Desktop desktop,string input) {
            return desktop.Run(Commands.Parse(input),CancellationToken.None).GetAwaiter().GetResult();
        }
        static void Main() {
            StepIs("नया टैब खोलो।",Kind.Key,"new tab");
            StepIs("नीचे स्क्रॉल करो।",Kind.Scroll,"down");
            StepIs("Niche, scroll, Karo.",Kind.Scroll,"down");
            StepIs("लिखो आज फिर click करो।",Kind.Type,"आज फिर click करो।");
            StepIs("type karo Meet Priya phir click File",Kind.Type,"Meet Priya phir click File");
            StepIs("File pe click karo",Kind.Click,"File");
            StepIs("फ़ाइल दिखाओ।",Kind.Point,"File");
            StepIs("नोटपैड खोलो",Kind.App,"Notepad");
            StepIs("note Meet Priya and click File",Kind.Note,"Meet Priya and click File");
            StepIs("open example.org",Kind.Web,"https://example.org/");
            StepIs("center the window",Kind.Window,"center");
            StepIs("ispe click karo",Kind.Click,"it");
            var chain=Commands.Parse("Chrome kholo aur phir naya tab kholo");
            Check(chain.Steps.Count==2 && chain.Steps[0].Value=="Chrome" && chain.Steps[1].Value=="new tab","chain");
            Check(Commands.Control("Ruk jao!")=="stop" && Commands.Control("रुक जाओ।")=="stop","stop");
            Check(Commands.Control("माइक बंद करो")=="mute" && Commands.Control("type stop")=="","mute");
            Check(Commands.Control("Clear the note.")=="clear","clear");
            Check(Desktop.Sensitive("Delete all") && Desktop.Sensitive("Send") && !Desktop.Sensitive("File"),"manual confirmation");
            Reject(()=>Desktop.AppPath("cmd"),"unknown executable");
            foreach(string text in new[]{"open file:///etc","open https://name:pass@example.org","press enter","type A\nB","press control q","unlock my PC","new tab then new tab then new tab then new tab then new tab then new tab then new tab then new tab then new tab"})
                Reject(()=>Commands.Parse(text),text);

            string note=null;
            var desktop=new Desktop {Offline=()=>true,Progress=s=>{},Pin=s=>note=s};
            Check(Run(desktop,"How do I open a new tab?").Contains("CTRL + T"),"guidance text");
            Run(desktop,"Could you show me how to click File?");
            Run(desktop,"How do I open Notepad?");
            Run(desktop,"How do I type Hi?");
            Run(desktop,"How do I note hello?");
            Check(note==null && desktop.CapturedKeys.Count==0,"no execution for guidance");
            Run(desktop,"Please open a new tab");
            Check(desktop.CapturedKeys.Count==1 && desktop.CapturedKeys[0]=="^t","explicit Ctrl+T");
            Run(desktop,"नोट लिखो कल मिलते हैं");
            Check(note=="कल मिलते हैं","offline note");
            Reject(()=>Run(desktop,"new tab then search for cats"),"atomic offline block");
            Check(desktop.CapturedKeys.Count==1,"no partial execution");
            Reject(()=>Plan.Proposal("new tab then new tab then new tab then new tab then new tab",true),"plan length");
            Reject(()=>Plan.Proposal("how do I open a new tab?",true),"question proposal");
            Reject(()=>Plan.Proposal("search for recipes",true),"offline proposal");
            var proposal=Plan.Proposal("open example.org",false);
            Reject(()=>desktop.Run(proposal,CancellationToken.None).GetAwaiter().GetResult(),"offline at approval");
            var canceled=new CancellationToken(true);
            try { desktop.Run(chain,canceled).GetAwaiter().GetResult();throw new Exception("ignored cancellation"); }
            catch (OperationCanceledException) {count++;}

            var json=new JavaScriptSerializer();
            int calls=0;
            string models=json.Serialize(new {models=new[]{new {name=Planner.Model,digest=Planner.Digest}}});
            Planner.Transport fake=(url,body,token)=>{
                calls++;
                if (body==null) {
                    Check(url=="http://127.0.0.1:11434/api/tags","inventory before text");
                    return models;
                }
                Check(url=="http://127.0.0.1:11434/api/chat" && body.Contains(Planner.Model),"loopback only");
                return json.Serialize(new {model=Planner.Model,done=true,message=new {role="assistant",
                    content=json.Serialize(new {kind="ACTION",text="new tab"})}});
            };
            string reply=Planner.Suggest("a fresh tab",CancellationToken.None,fake);
            Check(reply=="ACTION new tab" && calls==2,"local model");
            var review=Plan.Proposal(reply.Substring(7),true);
            Check(desktop.CapturedKeys.Count==1,"proposal inert");
            desktop.Run(review,CancellationToken.None).GetAwaiter().GetResult();
            Check(desktop.CapturedKeys.Count==2,"explicit dispatch");
            foreach (string bad in new[]{"{\"models\":[]}",models.Replace(Planner.Digest,"other"),models.Replace("\"name\"","\"remote_host\":\"remote\",\"name\"")}) {
                models=bad;
                Reject(()=>Planner.Suggest("private",CancellationToken.None,fake),"missing or remote model");
            }
            Check(calls==5,"no text to unverified models");
            Console.WriteLine("{0} Windows checks passed. Simulated input and network. No GUI, microphone or real desktop actions.",count);
        }
    }
}
