using System;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;

namespace Vela {
    // The only model endpoint is the numeric loopback address. Never call a
    // pull endpoint, use a system proxy, or follow a local service redirect.
    static class Planner {
        internal const string Model = "qwen3:4b";
        internal const string Digest = "359d7dd4bcdab3d86b87d73ac27966f4dbb9f5efdfcc75d34a8764a09474fae7";
        const string Base = "http://127.0.0.1:11434/api/";
        internal delegate string Transport(string url, string body, CancellationToken cancel);

        static string Request(string url, string body, CancellationToken cancel) {
            var req = (HttpWebRequest)WebRequest.Create(url);
            req.Proxy = null;
            req.AllowAutoRedirect = false;
            req.UseDefaultCredentials = false;
            req.Timeout = body == null ? 3000 : 40000;
            req.ReadWriteTimeout = req.Timeout;
            using (cancel.Register(req.Abort)) {
                if (body != null) {
                    byte[] bytes = Encoding.UTF8.GetBytes(body);
                    req.Method = "POST";
                    req.ContentType = "application/json";
                    req.ContentLength = bytes.Length;
                    using (var output = req.GetRequestStream()) output.Write(bytes,0,bytes.Length);
                }
                using (var res = (HttpWebResponse)req.GetResponse()) {
                    if (res.StatusCode != HttpStatusCode.OK || res.ResponseUri != req.RequestUri || res.ContentLength > 1048576)
                        throw new InvalidDataException();
                    using (var reader = new StreamReader(res.GetResponseStream(),Encoding.UTF8)) {
                        char[] data = new char[1048577];
                        int count = reader.ReadBlock(data,0,data.Length);
                        if (count == data.Length) throw new InvalidDataException();
                        return new string(data,0,count);
                    }
                }
            }
        }

        internal static string Suggest(string text, CancellationToken cancel, Transport transport = null) {
            if (transport == null) transport = Request;
            var json = new JavaScriptSerializer { MaxJsonLength = 1048576 };
            cancel.ThrowIfCancellationRequested();
            var inventory = json.Deserialize<Dictionary<string,object>>(transport(Base+"tags",null,cancel));
            bool local = false;
            foreach (var item in (System.Collections.IEnumerable)inventory["models"]) {
                var row = (Dictionary<string,object>)item;
                if ((string)row["name"] == Model && (string)row["digest"] == Digest &&
                    !row.ContainsKey("remote_host") && !row.ContainsKey("remote_model")) local = true;
            }
            if (!local) throw new InvalidOperationException("The supported Qwen3 4B model is missing. Nothing was downloaded.");
            var payload = new {
                model = Model, stream = false, think = false, keep_alive = "2m",
                options = new { temperature = 0, num_predict = 150, num_ctx = 4096 },
                format = new { type="object", required=new[]{"kind","text"}, additionalProperties=false,
                    properties=new { kind=new { type="string", @enum=new[]{"ACTION","HINT"} }, text=new {type="string"} } },
                messages = new [] {
                    new {role="system", content="Translate an English, Hindi or Hinglish Windows request into JSON with kind ACTION or HINT and text. Questions get guidance only. No credentials, approvals, sending, deleting, purchases, or running code. For ACTION return only a command: open APP, open DOMAIN, search for QUERY, show me LABEL, click LABEL, type TEXT, scroll up/down, new tab, go back, center window, maximize window, note TEXT. Join up to four with then. Type, note or search comes last. Example: {\"kind\":\"ACTION\",\"text\":\"center window\"}."},
                    new {role="user", content=text.Substring(0,Math.Min(1000,text.Length))+"\n/no_think"}
                }
            };
            cancel.ThrowIfCancellationRequested();
            var response = json.Deserialize<Dictionary<string,object>>(transport(Base+"chat",json.Serialize(payload),cancel));
            cancel.ThrowIfCancellationRequested();
            var msg = (Dictionary<string,object>)response["message"];
            if ((string)response["model"] != Model || !(bool)response["done"] ||
                (response.ContainsKey("done_reason") && (string)response["done_reason"] == "length") ||
                (string)msg["role"] != "assistant" || msg.ContainsKey("tool_calls")) throw new InvalidDataException();
            var answer = json.Deserialize<Dictionary<string,string>>((string)msg["content"]);
            if (answer.Count != 2 || (answer["kind"] != "HINT" && answer["kind"] != "ACTION") ||
                String.IsNullOrWhiteSpace(answer["text"]) || answer["text"].IndexOfAny(new[]{'\r','\n'}) >= 0)
                throw new InvalidDataException();
            return answer["kind"]+" "+answer["text"];
        }
    }
}
