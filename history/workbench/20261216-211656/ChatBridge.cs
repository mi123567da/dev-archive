using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using Map = System.Collections.Generic.Dictionary<string, object>;
using Seq = System.Collections.Generic.List<object>;

// 每次请求完全独立。这里只转换正文，不访问网络、文件、凭据或全局会话。
internal static class ChatBridge
{
    private static readonly Encoding Utf8 = new UTF8Encoding(false, true);
    private const int MaxBody = 32 * 1024 * 1024;
    private const int MaxOutput = 16 * 1024 * 1024;
    private const int MaxCalls = 128;
    private const string BadRequest = "请求正文格式无效或包含不支持的字段。";
    private const string BadReply = "上游返回的对话数据无效或不完整。";
    private const string BadTool = "工具名称、参数或调用编号无效。";
    private const string BadHistory = "工具调用与结果不匹配，请提供完整的对话历史。";
    private const string TooLarge = "对话数据超过了协议转换的大小限制。";

    private static InvalidDataException Invalid(string message) { return new InvalidDataException(message); }
    private static Map Obj(params object[] pairs)
    {
        Map value = new Map(StringComparer.Ordinal);
        for (int i = 0; i < pairs.Length; i += 2) value.Add((string)pairs[i], pairs[i + 1]);
        return value;
    }
    private static object Get(Map map, string key)
    {
        object result;
        return map != null && map.TryGetValue(key, out result) ? result : null;
    }
    private static string Str(Map map, string key)
    {
        object value = Get(map, key);
        if (value != null && !(value is string)) throw Invalid("协议中的文本字段无效。");
        return (string)value;
    }
    private static string Required(Map map, string key)
    {
        string value = Str(map, key);
        if (String.IsNullOrWhiteSpace(value)) throw Invalid("协议缺少必要的文本字段。");
        return value;
    }
    private static Map AsMap(object value)
    {
        if (!(value is Map)) throw Invalid("协议中的对象格式无效。");
        return (Map)value;
    }
    private static Seq AsList(object value)
    {
        if (!(value is Seq)) throw Invalid("协议中的列表格式无效。");
        return (Seq)value;
    }
    private static long Integer(object value)
    {
        long n;
        if (!(value is Number) || !Int64.TryParse(((Number)value).Raw, NumberStyles.None,
            CultureInfo.InvariantCulture, out n)) throw Invalid("协议中的计数字段无效。");
        return n;
    }
    private static string Id(string prefix) { return prefix + Guid.NewGuid().ToString("N"); }
    private static string CallId(string value)
    {
        if (String.IsNullOrWhiteSpace(value) || value.Length > 512) throw Invalid(BadTool);
        foreach (char ch in value) if (Char.IsControl(ch)) throw Invalid(BadTool);
        return value;
    }

    internal static byte[] Request(byte[] responsesBody)
    {
        if (responsesBody == null || responsesBody.Length == 0) throw Invalid(BadRequest);
        if (responsesBody.Length > MaxBody) throw Invalid(TooLarge);
        try
        {
            int offset = responsesBody.Length >= 3 && responsesBody[0] == 239 &&
                responsesBody[1] == 187 && responsesBody[2] == 191 ? 3 : 0;
            Map input = Json.Parse(Utf8.GetString(responsesBody, offset, responsesBody.Length - offset));
            if (Get(input, "previous_response_id") != null || Get(input, "conversation") != null)
                throw Invalid("对话接口需要完整历史，无法通过远端会话编号续接。");
            object stream = Get(input, "stream") ?? true;
            if (!(stream is bool)) throw Invalid(BadRequest);
            Map chat = Obj("model", Required(input, "model"), "stream", stream,
                "messages", new History().ConvertInput(input));
            foreach (string key in new string[] { "temperature", "top_p", "max_output_tokens" })
            {
                object value = Get(input, key);
                if (value == null) continue;
                if (!(value is Number) || (key == "max_output_tokens" && Integer(value) < 1))
                    throw Invalid(BadRequest);
                chat[key == "max_output_tokens" ? "max_completion_tokens" : key] = value;
            }
            object reasoning = Get(input, "reasoning");
            string effort = reasoning == null ? null : Str(AsMap(reasoning), "effort");
            effort = effort ?? Str(input, "reasoning_effort");
            if (effort != null)
            {
                switch (effort)
                {
                    case "none": case "minimal": case "low": case "medium": case "high": case "xhigh":
                        chat["reasoning_effort"] = effort;
                        break;
                    default: throw Invalid("指定的推理强度不受支持。");
                }
            }
            Map format = Get(Get(input, "text") as Map, "format") as Map;
            if (format != null)
            {
                switch (Required(format, "type"))
                {
                    case "text": break;
                    case "json_object": chat["response_format"] = Obj("type", "json_object"); break;
                    case "json_schema":
                        Map schema = Obj("name", Required(format, "name"), "schema", AsMap(Get(format, "schema")));
                        CopyOptions(format, schema);
                        chat["response_format"] = Obj("type", "json_schema", "json_schema", schema);
                        break;
                    default: throw Invalid("指定的输出格式不受支持。");
                }
            }
            Tools(input, chat);
            return Utf8.GetBytes(Json.Encode(chat));
        }
        catch (DecoderFallbackException) { throw Invalid(BadRequest); }
        catch (EncoderFallbackException) { throw Invalid(BadRequest); }
    }

    // 两个入口没有共享请求上下文，用可逆的名称区分自定义工具、命名空间和普通同名函数。
    private sealed class ToolName
    {
        internal readonly string Name, Space;
        internal readonly bool Custom;
        internal ToolName(string name, string space, bool custom)
        {
            Check(name);
            if (space != null) Check(space);
            Name = name;
            Space = space;
            Custom = custom;
        }
        private static void Check(string name)
        {
            if (String.IsNullOrEmpty(name) || name.Length > 64) throw Invalid(BadTool);
            foreach (char c in name)
                if (!(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' ||
                    c >= '0' && c <= '9' || c == '-' || c == '_')) throw Invalid(BadTool);
        }
        internal string Wire()
        {
            if (Space == null && Custom && Name == "apply_patch") return Name;
            if (Space == null && !Custom && Name != "apply_patch" &&
                !Name.StartsWith("cb_", StringComparison.Ordinal)) return Name;
            string encoded = (Custom ? "cb_c" : "cb_f") +
                (Space ?? "").Length.ToString(CultureInfo.InvariantCulture) + "_" + Space + Name;
            Check(encoded);
            return encoded;
        }
        internal static ToolName Decode(string wire)
        {
            Check(wire);
            if (!wire.StartsWith("cb_", StringComparison.Ordinal))
                return new ToolName(wire, null, wire == "apply_patch");
            if (wire.Length < 7) throw Invalid(BadTool);
            int split = wire.IndexOf('_', 4);
            int length;
            if (split < 5 || (wire[3] != 'c' && wire[3] != 'f') ||
                !Int32.TryParse(wire.Substring(4, split - 4), NumberStyles.None,
                    CultureInfo.InvariantCulture, out length) || length >= wire.Length - split - 1)
                throw Invalid(BadTool);
            string space = length == 0 ? null : wire.Substring(split + 1, length);
            ToolName result = new ToolName(wire.Substring(split + 1 + length), space, wire[3] == 'c');
            if (result.Wire() != wire) throw Invalid(BadTool);
            return result;
        }
    }

    private static void CopyOptions(Map source, Map target)
    {
        if (Str(source, "description") != null) target["description"] = source["description"];
        if (Get(source, "strict") == null) return;
        if (!(source["strict"] is bool)) throw Invalid(BadTool);
        target["strict"] = source["strict"];
    }
    private static void AddTools(Seq list, string space, Map byName)
    {
        foreach (object value in list)
        {
            Map item = AsMap(value);
            string kind = Required(item, "type");
            if (kind == "namespace")
            {
                if (space != null) throw Invalid(BadTool);
                AddTools(AsList(Get(item, "tools")), Required(item, "name"), byName);
                continue;
            }
            // 内置搜索、图片生成等不能作为可执行函数发送。
            if (kind != "function" && kind != "custom") continue;
            string name = new ToolName(Required(item, "name"), space ?? Str(item, "namespace"),
                kind == "custom").Wire();
            if (byName.ContainsKey(name)) throw Invalid("工具名称重复，无法区分调用目标。");
            Map function = Obj("name", name);
            CopyOptions(item, function);
            if (kind == "custom")
            {
                function["parameters"] = Obj("type", "object", "properties", Obj("input",
                    Obj("type", "string", "description", "完整的原始工具输入，保留所有换行和空格。")),
                    "required", new Seq { "input" }, "additionalProperties", false);
            }
            else
            {
                function["parameters"] = Get(item, "parameters") == null
                    ? Obj("type", "object", "properties", Obj()) : AsMap(item["parameters"]);
            }
            byName.Add(name, Obj("type", "function", "function", function));
        }
    }
    private static string ChosenName(Map choice, Map tools)
    {
        string type = Required(choice, "type");
        if (type != "function" && type != "custom") throw Invalid("指定的内置工具不受对话接口支持。");
        string name = new ToolName(Required(choice, "name"), Str(choice, "namespace"), type == "custom").Wire();
        if (!tools.ContainsKey(name)) throw Invalid("指定的工具没有可用的声明。");
        return name;
    }
    private static void Tools(Map input, Map chat)
    {
        Map tools = Obj();
        if (Get(input, "tools") != null) AddTools(AsList(input["tools"]), null, tools);
        // 包内任务进程会把工具声明放在开发者输入项中，顶层可能完全没有 tools。
        // 重放历史时相同声明只发送一次，不允许不同声明悄悄覆盖同名工具。
        Seq history = Get(input, "input") as Seq;
        if (history != null)
        {
            foreach (object value in history)
            {
                Map item = AsMap(value);
                if (Str(item, "type") != "additional_tools") continue;
                string role = Str(item, "role");
                if (role != "developer" && role != "system") throw Invalid(BadTool);
                Map more = Obj();
                AddTools(AsList(Get(item, "tools")), null, more);
                foreach (KeyValuePair<string, object> tool in more)
                {
                    object prior;
                    if (!tools.TryGetValue(tool.Key, out prior)) tools.Add(tool.Key, tool.Value);
                    else if (Json.Encode(prior) != Json.Encode(tool.Value))
                        throw Invalid("不同工具声明使用了相同名称，无法确定调用目标。");
                }
            }
        }
        object choice = Get(input, "tool_choice");
        if (choice is Map)
        {
            Map selected = (Map)choice;
            if (Str(selected, "type") == "allowed_tools")
            {
                Map allowed = Obj();
                foreach (object value in AsList(Get(selected, "tools")))
                {
                    string name = ChosenName(AsMap(value), tools);
                    allowed[name] = tools[name];
                }
                if (allowed.Count == 0) throw Invalid("允许调用的工具列表为空。");
                tools = allowed;
                choice = Str(selected, "mode") ?? "auto";
            }
            else
            {
                choice = Obj("type", "function", "function", Obj("name", ChosenName(selected, tools)));
            }
        }
        if (choice != null && !(choice is Map) && !Object.Equals(choice, "auto") &&
            !Object.Equals(choice, "none") && !Object.Equals(choice, "required"))
            throw Invalid("工具选择方式不受支持。");
        if (tools.Count == 0)
        {
            if (Object.Equals(choice, "required")) throw Invalid("当前对话接口没有可调用的工具。");
            return;
        }
        chat["tools"] = new Seq(tools.Values);
        if (choice != null) chat["tool_choice"] = choice;
        if (Get(input, "parallel_tool_calls") == null) return;
        if (!(input["parallel_tool_calls"] is bool)) throw Invalid(BadRequest);
        chat["parallel_tool_calls"] = input["parallel_tool_calls"];
    }

    private sealed class History
    {
        private readonly Seq messages = new Seq();
        private readonly Seq calls = new Seq();
        private readonly Map expected = Obj();
        private readonly Map results = Obj();

        internal Seq ConvertInput(Map request)
        {
            string instructions = Str(request, "instructions");
            if (!String.IsNullOrEmpty(instructions)) messages.Add(Obj("role", "system", "content", instructions));
            object input = Get(request, "input");
            if (input is string) messages.Add(Obj("role", "user", "content", input));
            else
            {
                if (!(input is Seq) || ((Seq)input).Count == 0) throw Invalid("缺少对话输入。");
                foreach (object value in (Seq)input)
                {
                    Map item = AsMap(value);
                    string type = Str(item, "type") ?? "message";
                    switch (type)
                    {
                        case "additional_tools": break; // 由 Tools 统一提取，不作为消息发送。
                        case "reasoning": break; // 不转发加密推理或内部摘要。
                        case "function_call": case "custom_tool_call":
                            AddCall(item, type == "custom_tool_call");
                            break;
                        case "function_call_output": case "custom_tool_call_output":
                            AddResult(item, type == "custom_tool_call_output");
                            break;
                        case "message":
                            AddMessage(Required(item, "role"), Get(item, "content"));
                            break;
                        case "input_text": case "input_image":
                            AddMessage("user", new Seq { item });
                            break;
                        default: throw Invalid("对话历史包含无法转换的输入项。");
                    }
                }
            }
            if (calls.Count != 0) throw Invalid(BadHistory);
            if (messages.Count == 0) throw Invalid("缺少对话输入。");
            return messages;
        }

        private void AddMessage(string role, object content)
        {
            if (calls.Count != 0) throw Invalid(BadHistory);
            if (role == "developer") role = "system";
            if (role != "user" && role != "assistant" && role != "system") throw Invalid(BadRequest);
            messages.Add(Obj("role", role, "content", Content(content, role == "user", null)));
        }
        private void AddCall(Map item, bool custom)
        {
            string id = CallId(Str(item, "call_id"));
            if (expected.ContainsKey(id) || results.Count != 0 || calls.Count >= MaxCalls)
                throw Invalid(BadHistory);
            string name = new ToolName(Required(item, "name"), Str(item, "namespace"), custom).Wire();
            string arguments;
            if (custom)
            {
                if (!(Get(item, "input") is string)) throw Invalid(BadTool);
                arguments = Json.Encode(Obj("input", item["input"]));
            }
            else
            {
                object raw = Get(item, "arguments");
                arguments = raw is Map ? Json.Encode(raw) : raw as string;
                if (arguments == null) throw Invalid(BadTool);
                if (String.IsNullOrWhiteSpace(arguments)) arguments = "{}";
                Json.Parse(arguments);
            }
            calls.Add(Obj("id", id, "type", "function", "function", Obj("name", name, "arguments", arguments)));
            expected.Add(id, custom);
        }
        private void AddResult(Map item, bool custom)
        {
            string id = CallId(Str(item, "call_id"));
            if (!Object.Equals(Get(expected, id), custom) || results.ContainsKey(id) || Get(item, "output") == null)
                throw Invalid(BadHistory);
            results.Add(id, item["output"]);
            if (results.Count != calls.Count) return;

            Map previous = messages.Count == 0 ? null : (Map)messages[messages.Count - 1];
            if (Str(previous, "role") == "assistant" && !previous.ContainsKey("tool_calls"))
                previous["tool_calls"] = new Seq(calls);
            else messages.Add(Obj("role", "assistant", "content", null, "tool_calls", new Seq(calls)));

            Seq imageMessages = new Seq();
            foreach (Map call in calls)
            {
                string callId = (string)call["id"];
                Seq images = new Seq();
                object raw = results[callId];
                object content = raw is Map ? Json.Encode(raw) : Content(raw, false, images);
                if (images.Count > 0)
                {
                    // 对话接口的工具消息只能带文本，图片须等本组结果全部发送后再附上。
                    images.Insert(0, Obj("type", "text", "text", "以下图片来自工具调用 " + callId + "。"));
                    imageMessages.Add(Obj("role", "user", "content", images));
                    if (String.IsNullOrEmpty((string)content)) content = "工具返回的图片见后续消息。";
                }
                messages.Add(Obj("role", "tool", "tool_call_id", callId, "content", content));
            }
            messages.AddRange(imageMessages);
            calls.Clear();
            expected.Clear();
            results.Clear();
        }

        private static object Content(object value, bool allowImages, Seq toolImages)
        {
            if (value is string) return value;
            Seq parts = new Seq();
            StringBuilder text = new StringBuilder();
            bool hasImage = false;
            foreach (object part in AsList(value))
            {
                Map item = AsMap(part);
                string type = Required(item, "type");
                if (type == "input_text" || type == "output_text" || type == "text" || type == "refusal")
                {
                    string partText = Str(item, type == "refusal" ? "refusal" : "text");
                    if (partText == null) throw Invalid(BadRequest);
                    text.Append(partText);
                    parts.Add(Obj("type", "text", "text", partText));
                }
                else if ((type == "input_image" || type == "image_url") && (allowImages || toolImages != null))
                {
                    object source = Get(item, "image_url");
                    string url = source is string ? (string)source : Str(source as Map, "url");
                    if (String.IsNullOrWhiteSpace(url) ||
                        !(url.StartsWith("data:image/", StringComparison.OrdinalIgnoreCase) ||
                          url.StartsWith("https://", StringComparison.OrdinalIgnoreCase) ||
                          url.StartsWith("http://", StringComparison.OrdinalIgnoreCase)))
                        throw Invalid("图片需要有效的网址或内嵌数据，不支持远端文件编号。");
                    string detail = Str(item, "detail") ?? Str(source as Map, "detail");
                    Map image = Obj("url", url);
                    if (detail != null)
                    {
                        if (detail != "auto" && detail != "high" && detail != "low" && detail != "original")
                            throw Invalid("图片精度参数无效。");
                        image["detail"] = detail;
                    }
                    (toolImages ?? parts).Add(Obj("type", "image_url", "image_url", image));
                    hasImage = true;
                }
                else throw Invalid("对话内容包含无法转换的媒体或文件。");
            }
            return hasImage && allowImages ? (object)parts : text.ToString();
        }
    }

    internal enum RelayResult { Lost, Failed, Incomplete, Complete }

    internal static void Relay(Stream source, Stream destination, bool sse)
    {
        RelayWithStatus(source, destination, sse, null);
    }

    // 心跳只说明连接还在。调用方单独记录它，不作为首个内容事件或成功凭据。
    internal static RelayResult RelayWithStatus(Stream source, Stream destination, bool sse, Action<bool> activity)
    {
        if (source == null || destination == null || !source.CanRead || !destination.CanWrite ||
            Object.ReferenceEquals(source, destination)) throw Invalid("对话输入流或输出流不可用。");
        Reply reply = new Reply(destination);
        try
        {
            using (StreamReader reader = new StreamReader(source, Utf8, false, 4096, true))
            {
                int first = reader.Read();
                if (first == 0xfeff) first = reader.Read();
                while (first >= 0 && Json.Space((char)first)) first = reader.Read();
                if (first < 0) throw Invalid(BadReply);
                if (first == '{')
                {
                    StringBuilder body = new StringBuilder();
                    body.Append((char)first);
                    char[] buffer = new char[4096];
                    int count;
                    while ((count = reader.Read(buffer, 0, buffer.Length)) != 0)
                    {
                        if (body.Length + count > MaxBody) throw Invalid(TooLarge);
                        body.Append(buffer, 0, count);
                    }
                    if (activity != null) activity(false);
                    reply.Chunk(Json.Parse(body.ToString()), true);
                    reply.Finish(true);
                }
                else if (sse || first == ':' || first == 'd' || first == 'e' || first == 'i' || first == 'r')
                {
                    var frames = new Events(reader, first, true, activity);
                    string data;
                    bool done = false;
                    while (frames.Read(out data))
                    {
                        if (frames.Name == "error" || frames.Name == "response.failed")
                        {
                            reply.Result = RelayResult.Failed;
                            throw Invalid(BadReply);
                        }
                        if (IsDone(data)) { done = true; break; }
                        reply.Chunk(Json.Parse(data), false);
                    }
                    // 兼容老服务在 stop 后省略空行的纯文本。残缺帧绝不能提交工具。
                    if (frames.Partial && !reply.FinalText) throw Invalid(BadReply);
                    reply.Finish(done);
                }
                else throw Invalid(BadReply);
            }
            return reply.Result;
        }
        catch (InvalidDataException) { }
        catch (DecoderFallbackException) { }
        catch (EncoderFallbackException) { }
        catch (IOException) { }
        catch (InvalidOperationException) { }
        catch (TimeoutException) { }
        catch (NotSupportedException) { }
        if (reply.Writing) throw Invalid("无法写入对话事件流。");
        reply.Fail();
        return reply.Result;
    }

    internal static bool IsDone(string data)
    {
        return data.Length <= 64 && data.Trim() == "[DONE]";
    }

    // 桥和透传共用 SSE 分帧。只在空行提交，保留多行 data 之间的换行。
    // CR 单独结束一行，不能为了等可能到来的 LF 而阻塞已完整的终态。
    internal sealed class Events
    {
        private readonly TextReader input;
        private readonly bool chat;
        private readonly Action<bool> activity;
        private readonly int limit;
        private int first;
        private bool afterCr;
        private StringBuilder line = new StringBuilder();
        private string pending;
        internal string Name { get; private set; }
        internal bool Partial { get; private set; }

        internal Events(TextReader source, int initial, bool compatibility, Action<bool> observe)
        {
            input = source;
            first = initial == 0xfeff ? -2 : initial;
            chat = compatibility;
            limit = chat ? MaxBody : 2 * MaxBody;
            activity = observe;
        }

        private bool Line()
        {
            if (line.Length > 65536) line = new StringBuilder();
            else line.Length = 0;
            int ch = first == -2 ? input.Read() : first;
            first = -2;
            if (afterCr && ch == '\n') ch = input.Read();
            while (ch >= 0 && ch != '\r' && ch != '\n')
            {
                if (line.Length >= limit) throw Invalid(TooLarge);
                line.Append((char)ch);
                ch = input.Read();
            }
            afterCr = ch == '\r';
            return ch >= 0;
        }
        private int Field(string key)
        {
            if (line.Length < key.Length) return -1;
            for (int i = 0; i < key.Length; ++i) if (line[i] != key[i]) return -1;
            int k = key.Length;
            if (k == line.Length) return k;
            // 兼容网关在冒号前插入少量空格或制表符。限定探测长度，避免扫描长行。
            while (k < line.Length && k < 32 && (line[k] == ' ' || line[k] == '\t')) ++k;
            return k < line.Length && line[k] == ':' ? k + 1 : -1;
        }
        private string Payload(int start)
        {
            if (line.Length <= start) return "";
            if (line[start] == ' ') ++start;
            return line.ToString(start, line.Length - start);
        }
        private static bool Adjacent(string prev, string next)
        {
            int i = prev.Length - 1, j = 0;
            while (i >= 0 && Json.Space(prev[i])) --i;
            while (j < next.Length && Json.Space(next[j])) ++j;
            return i >= 0 && prev[i] == '}' && (j < next.Length && next[j] == '{' || IsDone(next));
        }
        internal bool Read(out string data)
        {
            if (Partial) { data = null; return false; }
            Name = "";
            data = pending;
            pending = null;
            StringBuilder multi = null;
            for (;;)
            {
                bool more = Line();
                if (!more && line.Length != 0) Partial = true;
                if (line.Length == 0 || !more && !chat)
                {
                    if (!more)
                    {
                        Partial = Partial || data != null || Name.Length != 0;
                        if (Partial && !chat) throw Invalid(BadReply);
                    }
                    if (multi != null) data = multi.ToString();
                    if ((Name=="error" || Name=="response.failed" || Name=="response.cancelled" || Name=="response.incomplete") &&
                        String.IsNullOrWhiteSpace(data)) data="{}";
                    if (data != null)
                    {
                        if (!String.IsNullOrWhiteSpace(data) && !IsPing(Name, data))
                        {
                            if (activity != null) activity(false);
                            return true;
                        }
                        if (activity != null) activity(true);
                    }
                    else if ((Name == "ping" || Name == "heartbeat") && more && activity != null) activity(true);
                    if (!more) return false;
                    Name = "";
                    data = null;
                    multi = null;
                    continue;
                }
                int offset;
                if (line[0] == ':')
                {
                    if (activity != null) activity(true);
                }
                else if ((offset = Field("event")) >= 0)
                {
                    if (line.Length > 512) throw Invalid(BadReply);
                    Name = Payload(offset).Trim();
                }
                else if ((offset = Field("data")) >= 0)
                {
                    string part = Payload(offset);
                    if (data == null) data = part;
                    else if (chat && multi == null && Adjacent(data, part))
                    {
                        // 某些 Chat 服务在两个独立 JSON 之间只留一个换行。
                        pending = part;
                        if (activity != null) activity(false);
                        return true;
                    }
                    else
                    {
                        if (multi == null) multi = new StringBuilder(data);
                        if (multi.Length >= limit - part.Length) throw Invalid(TooLarge);
                        multi.Append('\n').Append(part);
                    }
                }
            }
        }
        private static bool IsPing(string name, string data)
        {
            if (data.Length > 128 || name == "error" || name == "response.failed") return false;
            string value = data.Trim();
            if (value == "ping" || value == "keep-alive" || value == "{}") return true;
            if (!value.StartsWith("{", StringComparison.Ordinal) ||
                value.Length > 8 && !value.Contains("ping") && !value.Contains("heartbeat")) return false;
            Map item = Json.Parse(value);
            return item.Count == 0 || item.Count == 1 &&
                (Object.Equals(Get(item, "type"), "ping") || Object.Equals(Get(item, "type"), "heartbeat"));
        }
    }

    private sealed class Reply
    {
        private readonly Stream destination;
        private readonly string id = Id("resp_");
        private readonly long created = (DateTime.UtcNow.Ticks - 621355968000000000L) / TimeSpan.TicksPerSecond;
        private readonly Seq output = new Seq();
        private readonly SortedDictionary<int, Call> calls = new SortedDictionary<int, Call>();
        private int nextCall;
        private readonly HashSet<string> callIds = new HashSet<string>(StringComparer.Ordinal);
        private readonly StringBuilder text = new StringBuilder();
        private int sequence, totalSize, textIndex = -1;
        private string messageId, finish, model;
        private Map usage, failure;
        private bool started, fullMessage;
        internal bool Writing;
        internal RelayResult Result = RelayResult.Lost;
        internal bool FinalText { get { return calls.Count == 0 && finish == "stop" && text.Length > 0; } }

        internal Reply(Stream stream) { destination = stream; }

        private void Send(string type, Map fields)
        {
            fields["type"] = type;
            fields["sequence_number"] = sequence++;
            byte[] bytes = Utf8.GetBytes("event: " + type + "\ndata: " + Json.Encode(fields) + "\n\n");
            Writing = true;
            try
            {
                destination.Write(bytes, 0, bytes.Length);
                destination.Flush();
            }
            catch (IOException) { throw Invalid("无法写入对话事件流。"); }
            catch (InvalidOperationException) { throw Invalid("对话事件流已关闭。"); }
            catch (TimeoutException) { throw Invalid("写入对话事件流超时。"); }
            catch (NotSupportedException) { throw Invalid("无法写入对话事件流。"); }
            Writing = false;
        }
        private void Response(string status, object error, object incomplete)
        {
            Map response = Obj("id", id, "object", "response", "created_at", created, "status", status,
                "output", status == "failed" ? new Seq() : output, "error", error, "incomplete_details", incomplete,
                "usage", status == "in_progress" ? null : usage);
            if (model != null) response["model"] = model;
            if (!started)
            {
                started = true;
                Send("response.created", Obj("response", response));
            }
            Send("response." + status, Obj("response", response));
        }
        private void Start()
        {
            if (!started) Response("in_progress", null, null);
        }
        internal void Fail()
        {
            if (!started) model = null;
            Start();
            Response("failed", failure ?? Obj("code", "invalid_response", "message", BadReply), null);
        }
        private void CheckError(Map record)
        {
            object error = Get(record, "error");
            if (error == null && !Object.Equals(Get(record, "type"), "error") &&
                !Object.Equals(Get(record, "type"), "response.failed")) return;
            Result = RelayResult.Failed;
            Map details = error as Map ?? record;
            string code = Get(details, "code") as string ?? Get(details, "type") as string;
            // 只保留已知的分类，禁止透传上游的自由文本、请求标识及地址。
            switch (code)
            {
                case "context_length_exceeded":
                    failure = Obj("code", code, "message", "对话内容超过了模型的上下文上限。");
                    break;
                case "rate_limit_exceeded":
                    failure = Obj("code", code, "message", "上游服务暂时限制了请求频率。");
                    break;
                case "invalid_request_error":
                    failure = Obj("code", code, "message", "上游服务不接受当前对话参数。");
                    break;
                case "model_not_found":
                    failure = Obj("code", code, "message", "上游服务无法使用指定模型。");
                    break;
            }
            throw Invalid(BadReply);
        }
        private void Count(int size)
        {
            if (size > MaxOutput - totalSize) throw Invalid(TooLarge);
            totalSize += size;
        }
        internal void Chunk(Map chunk, bool single)
        {
            CheckError(chunk);
            if (!started && Get(chunk, "model") is string)
            {
                string candidate = (string)chunk["model"];
                if (candidate.Length > 0 && candidate.Length <= 256) model = candidate;
            }
            if (Get(chunk, "usage") != null) usage = Usage(AsMap(chunk["usage"]));
            if (Get(chunk, "choices") == null && Get(chunk, "usage") != null) return;
            Seq choices = AsList(Get(chunk, "choices"));
            if (choices.Count == 0) return;
            if (choices.Count != 1) throw Invalid(BadReply);
            Map choice = AsMap(choices[0]);
            CheckError(choice);
            if (Get(choice, "index") != null && Integer(choice["index"]) != 0) throw Invalid(BadReply);
            string reason = Str(choice, "finish_reason");
            if (reason != null && reason != "stop" && reason != "tool_calls" && reason != "function_call" &&
                !IsIncomplete(reason))
            {
                Result = RelayResult.Failed;
                throw Invalid(BadReply);
            }
            object message = Get(choice, "message");
            object delta = Get(choice, "delta");
            if (message != null && delta != null || single && message == null && !IsIncomplete(reason) ||
                message == null && delta == null && reason == null) throw Invalid(BadReply);
            if (message != null)
            {
                if (fullMessage || text.Length != 0 || calls.Count != 0) throw Invalid(BadReply);
                fullMessage = true;
            }
            else if (fullMessage && delta != null) throw Invalid(BadReply);
            if (message != null || delta != null)
            {
                Map content = AsMap(message ?? delta);
                string role = Str(content, "role");
                CheckError(content);
                if (role != null && role != "assistant") throw Invalid(BadReply);
                if (finish != null && content.Count != 0) throw Invalid(BadReply);
                Start();
                object raw = Get(content, "content");
                if (raw is string) AddText((string)raw);
                else if (raw != null)
                {
                    foreach (object value in AsList(raw))
                    {
                        Map part = AsMap(value);
                        string kind = Str(part, "type");
                        if (kind != "text" && kind != "output_text") throw Invalid(BadReply);
                        AddText(Str(part, "text") ?? "");
                    }
                }
                if (Get(content, "refusal") != null) AddText(Str(content, "refusal"));
                object tools = Get(content, "tool_calls");
                object legacy = Get(content, "function_call");
                if (legacy != null && tools != null) throw Invalid(BadTool);
                if (tools != null)
                {
                    Seq list = AsList(tools);
                    for (int i = 0; i < list.Count; ++i)
                    {
                        Map tool = AsMap(list[i]);
                        if (message == null && list.Count > 1 && Get(tool, "index") == null) throw Invalid(BadTool);
                        long index = Get(tool, "index") == null ? i : Integer(tool["index"]);
                        if (index >= MaxCalls || fullMessage && calls.ContainsKey((int)index)) throw Invalid(BadTool);
                        AddCall((int)index, tool, false);
                    }
                }
                if (legacy != null) AddCall(0, Obj("function", legacy), true);
            }
            if (reason != null)
            {
                if (finish != null && finish != reason) throw Invalid(BadReply);
                finish = reason;
            }
        }

        private static long Tokens(Map map, string name)
        {
            object n = Get(map, name);
            return n == null ? 0L : Integer(n);
        }
        private static Map Usage(Map raw)
        {
            long input = Tokens(raw, "prompt_tokens"), result = Tokens(raw, "completion_tokens");
            if (input > Int64.MaxValue - result) throw Invalid(BadReply);
            long total = Get(raw, "total_tokens") == null ? input + result : Tokens(raw, "total_tokens");
            Map details = Get(raw, "prompt_tokens_details") as Map;
            long cached = Get(details, "cached_tokens") == null ?
                Tokens(raw, "prompt_cache_hit_tokens") : Tokens(details, "cached_tokens");
            long reasoning = Tokens(Get(raw, "completion_tokens_details") as Map, "reasoning_tokens");
            return Obj("input_tokens", input, "output_tokens", result, "total_tokens", total,
                "input_tokens_details", Obj("cached_tokens", cached),
                "output_tokens_details", Obj("reasoning_tokens", reasoning));
        }

        private static Map Part(string value)
        {
            return Obj("type", "output_text", "text", value, "annotations", new Seq(), "logprobs", new Seq());
        }
        private Map TextEvent()
        {
            return Obj("item_id", messageId, "output_index", textIndex, "content_index", 0);
        }
        private void AddText(string value)
        {
            if (value.Length == 0) return;
            Count(value.Length);
            if (textIndex < 0)
            {
                textIndex = output.Count;
                messageId = Id("msg_");
                Map message = Obj("id", messageId, "type", "message", "role", "assistant",
                    "status", "in_progress", "content", new Seq());
                output.Add(message);
                Send("response.output_item.added", Obj("output_index", textIndex, "item", message));
                Map added = TextEvent();
                added["part"] = Part("");
                Send("response.content_part.added", added);
            }
            text.Append(value);
            Map fields = TextEvent();
            fields["delta"] = value;
            fields["logprobs"] = new Seq();
            Send("response.output_text.delta", fields);
        }
        private void EndText(bool incomplete)
        {
            if (textIndex < 0) return;
            string value = text.ToString();
            Map part = Part(value);
            Map item = (Map)output[textIndex];
            item["status"] = incomplete ? "incomplete" : "completed";
            item["content"] = new Seq { part };
            Map done = TextEvent();
            done["text"] = value;
            done["logprobs"] = new Seq();
            Send("response.output_text.done", done);
            Map end = TextEvent();
            end["part"] = part;
            Send("response.content_part.done", end);
            Send("response.output_item.done", Obj("output_index", textIndex, "item", item));
        }

        private sealed class Call
        {
            internal readonly StringBuilder Raw = new StringBuilder();
            internal string Id, Wire = "", Value;
            internal int Index = -1;
            internal bool Legacy, Native;
            internal ToolName Tool;
            internal CustomInput Decoder;
            internal Map Item;
            internal string Field { get { return Tool.Custom ? "input" : "arguments"; } }
            internal string Event { get { return Tool.Custom ? "response.custom_tool_call_input." :
                "response.function_call_arguments."; } }
            internal Map Fields()
            {
                return Obj("item_id", Item["id"], "output_index", Index, "call_id", Id);
            }
        }

        private void AddCall(int index, Map fragment, bool legacy)
        {
            string kind = Str(fragment, "type");
            if (kind != null && kind != "function" && kind != "custom") throw Invalid(BadTool);
            Call call;
            bool native = kind == "custom" || Get(fragment, "custom") != null;
            if (!calls.TryGetValue(index, out call))
            {
                if (calls.Count != 0 && (legacy || calls.ContainsKey(0) && calls[0].Legacy)) throw Invalid(BadTool);
                call = new Call { Legacy = legacy, Native = native, Id = legacy ? Id("call_") : null };
                calls.Add(index, call);
            }
            if (legacy != call.Legacy || (kind != null && native != call.Native) ||
                Get(fragment, call.Native ? "function" : "custom") != null) throw Invalid(BadTool);
            string id = Str(fragment, "id");
            if (!String.IsNullOrEmpty(id))
            {
                if (call.Id != null && call.Id != id) throw Invalid(BadTool);
                call.Id = CallId(id);
            }
            object body = Get(fragment, call.Native ? "custom" : "function");
            Map function = body == null ? null : AsMap(body);
            string name = Str(function, "name");
            if (!String.IsNullOrEmpty(name) && name != call.Wire)
            {
                if (call.Index >= 0 || call.Wire.Length + name.Length > 64) throw Invalid(BadTool);
                call.Wire += name;
            }
            object raw = Get(function, call.Native ? "input" : "arguments");
            string delta = "";
            if (raw is Map && !call.Native) delta = Json.Encode(raw);
            else if (raw != null) delta = raw as string;
            if (delta == null) throw Invalid(BadTool);
            Count(delta.Length);
            call.Raw.Append(delta);
            if (call.Index >= 0) EmitArguments(call, delta);
            // 不让后到的完整调用抢占前面仍在拼接名称或等待编号的调用位置。
            Call ready;
            while (calls.TryGetValue(nextCall, out ready) && (ready.Id != null || fullMessage) &&
                ready.Wire.Length > 0 && ready.Raw.Length > 0)
            {
                BeginCall(ready);
                ++nextCall;
            }
        }
        private void BeginCall(Call call)
        {
            if (call.Id == null) call.Id = Id("call_");
            if (!callIds.Add(call.Id)) throw Invalid(BadTool);
            call.Tool = call.Native ? new ToolName(call.Wire, null, true) : ToolName.Decode(call.Wire);
            bool custom = call.Tool.Custom;
            if (custom && !call.Native) call.Decoder = new CustomInput();
            call.Index = output.Count;
            call.Item = Obj("id", Id(custom ? "ctc_" : "fc_"), "type", custom ? "custom_tool_call" : "function_call",
                "name", call.Tool.Name, "call_id", call.Id, call.Field, "", "status", "in_progress");
            if (call.Tool.Space != null) call.Item["namespace"] = call.Tool.Space;
            output.Add(call.Item);
            Send("response.output_item.added", Obj("output_index", call.Index, "item", call.Item));
            EmitArguments(call, call.Raw.ToString());
        }
        private void EmitArguments(Call call, string delta)
        {
            if (call.Decoder != null) delta = call.Decoder.Push(delta);
            if (delta.Length == 0) return;
            Map fields = call.Fields();
            fields["delta"] = delta;
            Send(call.Event + "delta", fields);
        }
        private void PrepareCall(Call call)
        {
            if (call.Index < 0) BeginCall(call);
            string value = call.Raw.ToString();
            if (!call.Native)
            {
                Map arguments = Json.Parse(value);
                if (call.Tool.Custom)
                {
                    if (arguments.Count != 1) throw Invalid(BadTool);
                    value = Str(arguments, "input") ?? (call.Tool.Name == "apply_patch" ? Str(arguments, "patch") : null);
                    if (value == null || !call.Decoder.Complete || call.Decoder.Length != value.Length)
                        throw Invalid(BadTool);
                }
            }
            if (call.Tool.Custom && String.IsNullOrWhiteSpace(value)) throw Invalid(BadTool);
            call.Value = value;
        }
        private void EndCall(Call call)
        {
            Map fields = call.Fields();
            fields[call.Field] = call.Value;
            fields["name"] = call.Tool.Name;
            Send(call.Event + "done", fields);
            call.Item[call.Field] = call.Value;
            call.Item["status"] = "completed";
            Send("response.output_item.done", Obj("output_index", call.Index, "item", call.Item));
        }
        private static bool IsIncomplete(string reason)
        {
            return reason == "length" || reason == "max_tokens" || reason == "content_filter";
        }
        internal void Finish(bool explicitEnd)
        {
            bool incomplete = IsIncomplete(finish);
            if (!incomplete)
            {
                if (finish == null && !explicitEnd && !fullMessage) throw Invalid(BadReply);
                if (calls.Count != 0 && finish == null) throw Invalid(BadTool);
                if (calls.Count == 0 && (text.Length == 0 || finish == "tool_calls" || finish == "function_call"))
                    throw Invalid(BadReply);
                // 客户端收到完成项即可执行工具。先校验整组，防止截断或错误帧触发部分执行。
                foreach (Call call in calls.Values) PrepareCall(call);
            }
            Start();
            EndText(incomplete);
            if (incomplete)
            {
                foreach (Call call in calls.Values)
                {
                    if (call.Item == null) continue;
                    call.Item["status"] = "incomplete";
                    if (!call.Tool.Custom || call.Native) call.Item[call.Field] = call.Raw.ToString();
                }
                Response("incomplete", null, Obj("reason",
                    finish == "content_filter" ? "content_filter" : "max_output_tokens"));
                Result = RelayResult.Incomplete;
                return;
            }
            foreach (Call call in calls.Values) EndCall(call);
            Response("completed", null, null);
            Result = RelayResult.Complete;
        }
    }

    // 自定义工具以单个字符串参数传输。增量解码跨帧的反斜杠、十六进制转义和代理对。
    // 完成时仍对原始参数整体做一次严格解析，校验封装和字段数。
    private sealed class CustomInput
    {
        private string header = "";
        private int state, digits, scalar;
        private char high;
        internal int Length;
        internal bool Complete { get { return state == 4 && high == 0; } }

        internal string Push(string fragment)
        {
            StringBuilder result = new StringBuilder();
            foreach (char ch in fragment)
            {
                char value;
                if (state == 0)
                {
                    if (Json.Space(ch)) continue;
                    header += ch;
                    if (header == "{\"input\":\"" || header == "{\"patch\":\"") state = 1;
                    else if (header.Length >= 10) throw Invalid(BadTool);
                    continue;
                }
                if (state == 4) continue;
                if (state == 3)
                {
                    scalar = scalar * 16 + Json.Hex(ch);
                    if (++digits != 4) continue;
                    state = 1;
                    value = (char)scalar;
                }
                else if (state == 2)
                {
                    if (ch == 'u') { state = 3; digits = scalar = 0; continue; }
                    value = Json.Escape(ch);
                    state = 1;
                }
                else
                {
                    if (ch == '"') { state = 4; continue; }
                    if (ch == '\\') { state = 2; continue; }
                    if (ch < 32) throw Invalid(BadTool);
                    value = ch;
                }
                if (high != 0)
                {
                    if (!Char.IsLowSurrogate(value)) throw Invalid(BadTool);
                    result.Append(high);
                    high = (char)0;
                }
                else if (Char.IsHighSurrogate(value)) { high = value; continue; }
                else if (Char.IsLowSurrogate(value)) throw Invalid(BadTool);
                result.Append(value);
            }
            Length += result.Length;
            return result.ToString();
        }
    }

    // 严格保留数值字面量及任意工具架构字段，不做日期或类型推断，不依赖额外程序集。
    private sealed class Number
    {
        internal readonly string Raw;
        internal Number(string raw) { Raw = raw; }
    }
    // 透传只读事件信封，跳过正文和图片的字符串分配。完整校验直到 JSON 末尾，
    // 避免工具参数、输出项中的同名字段或被截断的 JSON 冒充终态。
    internal sealed class Envelope
    {
        internal string Type, Status, Usage, Error, ItemType, CallId;
        internal bool HasResponse, HasId, HasError;
        internal int LongestValue;
    }

    internal static Envelope Inspect(string data)
    {
        return Json.Inspect(data);
    }

    private sealed class Json
    {
        private const string Bad = "协议正文不是有效的结构化数据。";
        private readonly string source;
        private int pos, nodes, longestValue;
        private Json(string text) { source = text; }

        internal static Map Parse(string text)
        {
            Json reader = new Json(text);
            Map result = AsMap(reader.Value(0));
            reader.Skip();
            if (reader.pos != text.Length) throw Invalid(Bad);
            return result;
        }
        internal static Envelope Inspect(string text)
        {
            var reader = new Json(text);
            var info = new Envelope();
            reader.Header(info, true);
            reader.Skip();
            if (reader.pos != text.Length) throw Invalid(Bad);
            info.LongestValue = reader.longestValue;
            return info;
        }
        private void Header(Envelope info, bool top, bool item = false)
        {
            Skip();
            if (!Take('{')) throw Invalid(Bad);
            Skip();
            if (Take('}')) return;
            var names = new HashSet<string>(StringComparer.Ordinal);
            do
            {
                Skip();
                string key = ReadString(true, 4096);
                Skip();
                if (!names.Add(key) || !Take(':')) throw Invalid(Bad);
                Skip();
                if (pos == source.Length) throw Invalid(Bad);
                if (item)
                {
                    if (key == "type") info.ItemType = ReadString(true, 512);
                    else if (key == "call_id" && source[pos] == '"') info.CallId = ReadString(true, 4096);
                    else Value(2, false);
                }
                else if (top && key == "type") info.Type = ReadString(true, 512);
                else if (top && key == "item" && source[pos] == '{') Header(info, false, true);
                else if (top && key == "response" && source[pos] == '{')
                {
                    info.HasResponse = true;
                    info.Status = null;
                    Header(info, false);
                }
                else if (key == "status" && (!top || !info.HasResponse)) info.Status = ReadString(true, 128);
                else if (!top && key == "id" && source[pos] == '"')
                    info.HasId = !String.IsNullOrWhiteSpace(ReadString(true, 4096));
                else
                {
                    int start = pos;
                    Value(2, false);
                    if (key == "error" && source[start] != 'n')
                    {
                        info.HasError = true;
                        if (pos - start < 16384) info.Error = source.Substring(start, pos - start);
                    }
                    if (!top && key == "usage" && pos - start < 65536)
                        info.Usage = source.Substring(start, pos - start);
                }
                Skip();
            } while (Take(','));
            if (!Take('}')) throw Invalid(Bad);
        }
        internal static bool Space(char ch)
        {
            return ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n';
        }
        private void Skip() { while (pos < source.Length && Space(source[pos])) ++pos; }
        private bool Take(char ch)
        {
            if (pos == source.Length || source[pos] != ch) return false;
            ++pos;
            return true;
        }
        private bool Word(string word)
        {
            if (source.Length - pos < word.Length ||
                String.CompareOrdinal(source, pos, word, 0, word.Length) != 0) return false;
            pos += word.Length;
            return true;
        }
        private object Value(int depth, bool keep = true)
        {
            if (depth > 96 || ++nodes > 500000) throw Invalid(TooLarge);
            Skip();
            if (pos == source.Length) throw Invalid(Bad);
            if (Take('{'))
            {
                Map map = keep ? Obj() : null;
                Skip();
                if (Take('}')) return map;
                do
                {
                    Skip();
                    string key = ReadString(keep);
                    Skip();
                    if (!Take(':') || keep && map.ContainsKey(key)) throw Invalid(Bad);
                    object value = Value(depth + 1, keep);
                    if (keep) map.Add(key, value);
                    Skip();
                } while (Take(','));
                if (!Take('}')) throw Invalid(Bad);
                return map;
            }
            if (Take('['))
            {
                Seq list = keep ? new Seq() : null;
                Skip();
                if (Take(']')) return list;
                do
                {
                    object value = Value(depth + 1, keep);
                    if (keep) list.Add(value);
                    Skip();
                } while (Take(','));
                if (!Take(']')) throw Invalid(Bad);
                return list;
            }
            if (source[pos] == '"') return ReadString(keep);
            if (Word("null")) return null;
            if (Word("true")) return true;
            if (Word("false")) return false;
            int start = pos;
            Take('-');
            if (!Take('0')) Digits();
            if (Take('.')) Digits();
            if (Take('E') || Take('e'))
            {
                if (!Take('-')) Take('+');
                Digits();
            }
            return keep ? new Number(source.Substring(start, pos - start)) : null;
        }
        private void Digits()
        {
            int start = pos;
            while (pos < source.Length && source[pos] >= '0' && source[pos] <= '9') ++pos;
            if (pos == start) throw Invalid(Bad);
        }
        internal static int Hex(char ch)
        {
            if (ch >= '0' && ch <= '9') return ch - '0';
            if (ch >= 'a' && ch <= 'f') return ch - 'a' + 10;
            if (ch >= 'A' && ch <= 'F') return ch - 'A' + 10;
            throw Invalid(Bad);
        }
        internal static char Escape(char ch)
        {
            switch (ch)
            {
                case '\\': case '"': case '/': return ch;
                case 'b': return '\b';
                case 'f': return '\f';
                case 'n': return '\n';
                case 'r': return '\r';
                case 't': return '\t';
                default: throw Invalid(Bad);
            }
        }
        private string ReadString(bool keep, int limit = Int32.MaxValue)
        {
            if (!Take('"')) throw Invalid(Bad);
            int start = pos, escapes = 0;
            StringBuilder result = null;
            bool high = false;
            while (pos < source.Length)
            {
                if (pos - start > limit) throw Invalid(TooLarge);
                char ch = source[pos++];
                if (ch == '"' && !high)
                {
                    if (!keep)
                    {
                        longestValue = Math.Max(longestValue, pos - start - 1 - escapes);
                        return null;
                    }
                    return result == null ? source.Substring(start, pos - start - 1) : result.ToString();
                }
                if (ch < 32) throw Invalid(Bad);
                if (ch == '\\')
                {
                    if (keep && result == null) result = new StringBuilder().Append(source, start, pos - start - 1);
                    if (pos == source.Length) throw Invalid(Bad);
                    ch = source[pos++];
                    escapes += ch == 'u' ? 5 : 1;
                    if (ch == 'u')
                    {
                        if (source.Length - pos < 4) throw Invalid(Bad);
                        int code = 0;
                        for (int k = 0; k < 4; ++k) code = code * 16 + Hex(source[pos++]);
                        ch = (char)code;
                    }
                    else ch = Escape(ch);
                }
                if (high != Char.IsLowSurrogate(ch)) throw Invalid(Bad);
                high = Char.IsHighSurrogate(ch);
                if (result != null) result.Append(ch);
            }
            throw Invalid(Bad);
        }

        internal static string Encode(object value)
        {
            StringBuilder result = new StringBuilder();
            Write(result, value);
            return result.ToString();
        }
        private static void Write(StringBuilder result, object value)
        {
            if (value == null) result.Append("null");
            else if (value is string) Quote(result, (string)value);
            else if (value is Number) result.Append(((Number)value).Raw);
            else if (value is bool) result.Append((bool)value ? "true" : "false");
            else if (value is long || value is int) result.Append(Convert.ToString(value, CultureInfo.InvariantCulture));
            else if (value is Map)
            {
                result.Append('{');
                bool first = true;
                foreach (KeyValuePair<string, object> pair in (Map)value)
                {
                    if (!first) result.Append(',');
                    Quote(result, pair.Key);
                    result.Append(':');
                    Write(result, pair.Value);
                    first = false;
                }
                result.Append('}');
            }
            else
            {
                Seq list = AsList(value);
                result.Append('[');
                for (int i = 0; i < list.Count; ++i)
                {
                    if (i != 0) result.Append(',');
                    Write(result, list[i]);
                }
                result.Append(']');
            }
        }
        private static void Quote(StringBuilder result, string text)
        {
            result.Append('"');
            foreach (char ch in text)
            {
                switch (ch)
                {
                    case '"': result.Append("\\\""); break;
                    case '\\': result.Append("\\\\"); break;
                    case '\n': result.Append("\\n"); break;
                    case '\r': result.Append("\\r"); break;
                    case '\t': result.Append("\\t"); break;
                    default:
                        if (ch < 32 || ch == '\u2028' || ch == '\u2029' || ch == '\u0085')
                            result.Append("\\u").Append(((int)ch).ToString("x4", CultureInfo.InvariantCulture));
                        else result.Append(ch);
                        break;
                }
            }
            result.Append('"');
        }
    }
}
