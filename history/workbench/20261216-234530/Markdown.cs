using System;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Documents;
using System.Windows.Threading;
using System.Collections.Generic;
using System.Text;
using System.Text.RegularExpressions;

internal sealed class Answer : RichTextBox {
    readonly StringBuilder source=new StringBuilder();
    readonly Dictionary<int,bool> wraps=new Dictionary<int,bool>();
    DispatcherTimer timer,idle;
    internal Action Rendered;
    internal string Tabular {
        get {
            var tables=new List<string>();
            foreach(Block b in Document.Blocks){
                var t=b as Table;
                if(t==null)t=b.Tag as Table;
                if(t==null)continue;
                var rows=new List<string>();
                foreach(TableRow r in t.RowGroups[0].Rows){
                    var fields=new List<string>();
                    foreach(TableCell c in r.Cells){
                        string field=PlainCell(c,false);
                        // A minus sign may also start a formula. Exempt only complete negative numbers.
                        if(Regex.IsMatch(field,@"^[=+@]") || field.StartsWith("-",StringComparison.Ordinal) &&
                           !Regex.IsMatch(field,@"^-(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?%?$"))field="'"+field;
                        fields.Add(field);
                    }
                    rows.Add(string.Join("\t",fields));
                }
                tables.Add(string.Join("\r\n",rows));
            }
            return string.Join("\r\n\r\n",tables);
        }
    }
    static string PlainInlines(InlineCollection items,bool targets=true){
        var result=new StringBuilder();
        foreach(Inline item in items){
            // Image button tooltips may contain a resolved path. Only copy the original Markdown target.
            var image=item as InlineUIContainer;
            if(image!=null && item.Tag is string){
                var button=image.Child as Button;
                result.Append(!targets && button!=null ? button.Tag as string : (string)item.Tag);
                continue;
            }
            var span=item as Span;
            if(span!=null && !(item is Hyperlink)){result.Append(PlainInlines(span.Inlines,targets));continue;}
            string text=new TextRange(item.ContentStart,item.ContentEnd).Text;
            result.Append(text);
            var target=targets && item is Hyperlink?item.ToolTip as string:null;
            if(!String.IsNullOrEmpty(target)&&text!=target)result.Append(" ("+target+")");
        }
        return result.ToString();
    }
    static string PlainCell(TableCell cell,bool targets=true){
        var lines=cell.Blocks.Cast<Block>().Select(b=>b is Paragraph
            ?PlainInlines(((Paragraph)b).Inlines,targets):new TextRange(b.ContentStart,b.ContentEnd).Text);
        return string.Join(" ",lines).Trim().Replace("\t"," ").Replace("\r\n"," ").Replace("\r"," ").Replace("\n"," ");
    }
    internal string Plain {
        get {
            var parts=new List<string>();
            foreach(Block b in Document.Blocks){
                var table=b as Table??b.Tag as Table;
                if(table!=null){
                    var rows=new List<string>();
                    foreach(TableRow r in table.RowGroups[0].Rows){
                        var fields=new List<string>();
                        foreach(TableCell c in r.Cells)fields.Add(PlainCell(c));
                        rows.Add(string.Join("\t",fields));
                    }
                    parts.Add(string.Join("\r\n",rows));continue;
                }
                if(b.Tag is string){parts.Add((string)b.Tag);continue;}
                var p=b as Paragraph;
                if(p!=null)parts.Add(PlainInlines(p.Inlines));
            }
            return string.Join("\r\n\r\n",parts);
        }
    }
    internal bool HasTable{get{return Document.Blocks.Cast<Block>().Any(b=>b is Table||b.Tag is Table);}}
    public string Text {
        get{return source.ToString();}
        set{
            if(wraps.Count>0&&!(value??"").StartsWith(Text,StringComparison.Ordinal))wraps.Clear();
            source.Clear();source.Append(value);Finish();
        }
    }
    public Answer(){
        IsReadOnly=true;IsTabStop=false;IsReadOnlyCaretVisible=false;
        HorizontalScrollBarVisibility=VerticalScrollBarVisibility=ScrollBarVisibility.Disabled;
        Padding=Margin=BorderThickness=new Thickness(0);
        Background=Brushes.Transparent;
        FontFamily=new FontFamily("Segoe UI, Microsoft YaHei UI");FontSize=16;
        IsUndoEnabled=false;IsDocumentEnabled=true;
    }
    public new void AppendText(string s){
        source.Append(s);
        if(idle!=null)idle.Stop();
        if(timer==null){timer=new DispatcherTimer(DispatcherPriority.Background){Interval=TimeSpan.FromMilliseconds(135)};timer.Tick+=delegate{Render(true);};}
        if(!timer.IsEnabled)timer.Start();
    }
    public void Finish(){Render(false);}
    void Render(bool preview){
        if(timer!=null)timer.Stop();
        if(idle!=null)idle.Stop();
        try {
            bool pending;
            Document=Markdown.Render(Text,wraps,preview,out pending);
            // 中断时可能没有结束事件。只为暂缓显示的尾部安排一次原文重排。
            if(pending){
                if(idle==null){idle=new DispatcherTimer(DispatcherPriority.Background){Interval=TimeSpan.FromSeconds(3)};idle.Tick+=delegate{Finish();};}
                idle.Start();
            }
        }
        catch{Document=new FlowDocument(new Paragraph(new Run(Text))){PagePadding=new Thickness(0),FontSize=16};}
        if(Rendered!=null)Rendered();
    }
}
// Shared by the renderer and the background text importer. No WPF state here.
internal static class Markdown {
    internal static Action<string> Put=Clipboard.SetText;
    internal static TextBox PlainBox(string s,bool code){
        var box=new TextBox{
            Text=s,IsReadOnly=true,IsReadOnlyCaretVisible=true,AcceptsReturn=true,AcceptsTab=true,IsUndoEnabled=false,
            TextWrapping=code?TextWrapping.NoWrap:TextWrapping.Wrap,FontFamily=code?Mono:new FontFamily("Segoe UI, Microsoft YaHei UI"),
            FontSize=code?13.5:15,BorderThickness=new Thickness(0),Background=Brushes.Transparent,Padding=new Thickness(9,6,9,9),Foreground=Body,
            MaxHeight=320,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,
            HorizontalScrollBarVisibility=code?ScrollBarVisibility.Auto:ScrollBarVisibility.Disabled
        };
        TextBlock.SetLineHeight(box,code?22:25);
        System.Windows.Automation.AutomationProperties.SetName(box,code?"代码内容":"纯文本内容");
        return box;
    }
    internal static Border PanelBox(TextBox box,string title){
        return BlockPanel(box,title,box.TextWrapping==TextWrapping.NoWrap?0:-1,null);
    }
    static Border BlockPanel(TextBox box,string title,int line,IDictionary<int,bool> wraps){
        var panel=new StackPanel();
        var top=new DockPanel{Margin=new Thickness(12,6,7,0)};
        var btn=new Button{Content="复制",ToolTip="复制框内内容",Foreground=Soft,Background=Brushes.Transparent,FontSize=12,Padding=new Thickness(9,4,9,4)};
        btn.Click+=async delegate{
            try{Put(box.Text);btn.Content="已复制";await System.Threading.Tasks.Task.Delay(900);}
            catch{btn.ToolTip="复制失败，请重试";}finally{btn.Content="复制";}
        };
        DockPanel.SetDock(btn,Dock.Right);top.Children.Add(btn);
        if(line>=0){
            bool enabled;
            if(wraps==null||!wraps.TryGetValue(line,out enabled))enabled=box.TextWrapping==TextWrapping.Wrap;
            var wrap=new CheckBox{Content="换行",IsChecked=enabled,ToolTip="仅对当前代码块自动换行，复制时保留原文",
                Foreground=Soft,FontSize=12,VerticalAlignment=VerticalAlignment.Center,Padding=new Thickness(4,1,9,1)};
            System.Windows.Automation.AutomationProperties.SetName(wrap,"当前代码块自动换行");
            Action apply=delegate{
                bool on=wrap.IsChecked==true;
                box.HorizontalScrollBarVisibility=on?ScrollBarVisibility.Disabled:ScrollBarVisibility.Auto;
                box.TextWrapping=on?TextWrapping.Wrap:TextWrapping.NoWrap;
            };
            apply();
            RoutedEventHandler changed=delegate{apply();if(wraps!=null)wraps[line]=wrap.IsChecked==true;};
            wrap.Checked+=changed;wrap.Unchecked+=changed;
            DockPanel.SetDock(wrap,Dock.Right);top.Children.Add(wrap);
        }
        top.Children.Add(new TextBlock{Text=title,FontWeight=FontWeights.SemiBold,FontSize=12,Foreground=Soft,VerticalAlignment=VerticalAlignment.Center,TextTrimming=TextTrimming.CharacterEllipsis});
        panel.Children.Add(top);panel.Children.Add(box);
        return new Border{Child=panel,CornerRadius=new CornerRadius(10),BorderThickness=new Thickness(1),BorderBrush=Rule,Background=Light};
    }
    static Brush Ink(string hex){var c=(Brush)new BrushConverter().ConvertFromString(hex);c.Freeze();return c;}
    static readonly Brush Body=Ink("#252321"),Soft=Ink("#625D57"),Rule=Ink("#E9E4DD"),Light=Ink("#F6F3EE"),Stripe=Ink("#FBFAF8"),Code=Ink("#333A50"),Accent=Ink("#206898");
    static readonly FontFamily Mono=new FontFamily("Cascadia Mono, Consolas, Microsoft YaHei UI");
    // Only matching backtick runs protect pipes, Markdown and URLs inside a code span.
    const string CodePattern=@"(?<!`)(?<ticks>`+)(?!`)(?<code>.+?)(?<!`)\k<ticks>(?!`)";
    // Delimiters inside a code or math span must not end emphasis or split a table cell.
    const string MathPattern=@"(?<formula>"+MathText.Pattern+@")";
    const string StyledText=@"(?>"+CodePattern+"|"+MathPattern+@"|.)+?";
    static readonly Regex CellToken=new Regex(CodePattern+"|"+MathPattern+@"|(?i:<br\s*/?>)",RegexOptions.Compiled,TimeSpan.FromMilliseconds(180));
    static readonly Regex Token=new Regex(@"(?<literal>"+CodePattern+@")|"+MathPattern+
        @"|(?<![\\/*])\*\*(?!\s)(?<strong>"+StyledText+@")(?<!\s)\*\*(?!\*)"+
        @"|(?<![A-Za-z0-9_\\/])__(?!\s)(?<strong>"+StyledText+@")(?<!\s)__(?![A-Za-z0-9_]|\.[a-zA-Z0-9])"+
        @"|(?<![\\/*])\*(?![\s*])(?<em>"+StyledText+@")(?<![\s*])\*(?!\*)"+
        @"|~~(?!\s)(?<strike>"+StyledText+@")(?<!\s)~~"+
        // Angle destinations can contain unmatched parentheses. Unquoted paths may contain spaces.
        @"|(?<image>!)?\[(?<label>[^\[\]\n]*)\]\((?>[ \t]*)(?<target><[^<>\n]+>|(?>[^()<>""\n]+|\((?<level>)|\)(?<-level>))+(?(level)(?!)))"+
        @"[ \t]*(?:(?<=[ \t])""[^""\n]*""[ \t]*)?\)"+
        @"|(?<url>(?<![A-Za-z0-9_])(?i:https?://)[^\s<>""`，。；：！？、【】「」“”（）]+)",RegexOptions.Compiled,TimeSpan.FromMilliseconds(180));
    static readonly Regex Heading=new Regex(@"^(#{1,6})\s+(.+)$");
    static readonly Regex Item=new Regex(@"^(\s*)([-+*]|\d{1,4}[.)])\s+(.+)$");
    static readonly Regex Separator=new Regex(@"^(?:-{3,}|\*{3,}|_{3,})$");
    static Paragraph Para(double above=0,double below=8){
        return new Paragraph{Margin=new Thickness(0,above,0,below),Padding=new Thickness(0),LineHeight=27,LineStackingStrategy=LineStackingStrategy.BlockLineHeight};
    }
    // MatchCollection is lazy. Finish matching before editing WPF so a timeout stays local to this line.
    static MatchCollection Matches(Regex pattern,string s){
        try{
            var matches=pattern.Matches(s);
            // 长行按实际排版片段限量，避免一段长文字使整行标记失效。
            int limit=pattern==Token&&s.Length>16000?1024:Int32.MaxValue;
            foreach(Match m in matches)if(--limit<0)return null;
            return matches;
        }catch(RegexMatchTimeoutException){return null;}
    }
    // 只在流式末行寻找未配对的起始标记。跳过已成对的代码、链接和强调。
    static readonly Regex Opening=new Regex(@"(?<![\\/*])\*\*(?![\s*])|(?<![A-Za-z0-9\\/*])\*(?![\s*])"+
        @"|(?<![A-Za-z0-9_\\/])_(?:_(?!\s)|\z)|(?<![\\`])`|(?<!\\)~(?:~(?!\s)|\z)"+
        @"|(?<!\\)!?\[[^\[\]]*\]\(|(?<![A-Za-z0-9_\\])!?\[[^\[\]]*\]?\z|(?<!\S)!\z|^ *#{1,6} *\z");
    static string PreviewLine(string raw,ref bool pending){
        var open=Opening.Match(raw);
        if(!open.Success)return raw;
        var complete=Matches(Token,raw);
        if(complete==null)return raw; // 超限或超时，整行按原文显示。
        foreach(Match token in complete){
            if(open.Index<token.Index)break;
            if(open.Index>=token.Index+token.Length)continue;
            open=Opening.Match(raw,token.Index+token.Length);
            if(!open.Success)return raw;
        }
        pending=true;
        return raw.Substring(0,open.Index);
    }
    static readonly FontFamily MathFont=new FontFamily("Cambria Math, Segoe UI Symbol, Microsoft YaHei UI");
    static Run MathRun(string plain){return new Run(plain){FontFamily=MathFont};}
    static bool DisplayFormula(FlowDocument doc,string[] lines,ref int at,string s){
        // Only consume a complete standalone display. Never swallow a code fence or
        // a new block after an invalid or incomplete formula.
        if(s!="\\["&&s!="$$")return false;
        string end=s=="$$"?"$$":"\\]";
        var math=new StringBuilder(s);
        for(int k=at+1;k<lines.Length&&k-at<=32;k++){
            string row=lines[k].Trim();
            if(row.Length==0||math.Length+row.Length>2050||row.IndexOf('`')>=0||row.StartsWith("~~~"))break;
            if(row==end){
                string plain=MathText.Format(math.Append(end).ToString());
                if(plain==null)return false;
                var block=Para();block.Margin=new Thickness(12,3,0,10);block.FontSize=17;
                block.Inlines.Add(MathRun(plain));doc.Blocks.Add(block);
                at=k+1;return true;
            }
            math.Append(" ").Append(row);
        }
        return false;
    }
    static void InlineText(InlineCollection set,string s,int depth=0,bool inLabel=false){
        if(s==null)return;
        var matches=depth>2?null:Matches(Token,s);
        if(matches==null||matches.Count==0){set.Add(new Run(s));return;}
        int cursor=0;
        foreach(Match m in matches){
            if(m.Index>cursor)set.Add(new Run(s.Substring(cursor,m.Index-cursor)));
            var g=m.Groups;
            if(g["literal"].Success){
                string code=g["code"].Value;
                if(code.StartsWith(" ")&&code.EndsWith(" ")&&code.Trim(' ').Length>0)code=code.Substring(1,code.Length-2);
                set.Add(new Run(code){FontFamily=Mono,FontSize=14,Foreground=Code,Background=Light});
            }else if(g["formula"].Success&&g["formula"].Index==m.Index){
                // Nested matches within emphasis are handled by its recursive call.
                string math=inLabel?null:MathText.Format(m.Value);
                set.Add(math==null?new Run(m.Value):MathRun(math));
            }else if(g["strong"].Success||g["em"].Success||g["strike"].Success){
                var span=new Span();
                string kind=g["strong"].Success?"strong":g["em"].Success?"em":"strike";
                if(kind=="strong")span.FontWeight=FontWeights.Bold;
                else if(kind=="em")span.FontStyle=FontStyles.Italic;
                else span.TextDecorations=TextDecorations.Strikethrough;
                InlineText(span.Inlines,g[kind].Value,depth+1,inLabel);
                set.Add(span);
            }else if(inLabel)set.Add(new Run(m.Value)); // WPF forbids nested hyperlinks.
            else if(g["label"].Success){
                string label=g["label"].Value;bool image=g["image"].Success;
                Span formatted=null;
                if(!image&&label.IndexOfAny(new[]{'`','*','_','~'})>=0){
                    formatted=new Span();InlineText(formatted.Inlines,label,depth+1,true);
                }
                ChatLinks.Add(set,label,g["target"].Value,image,Accent,formatted);
            }else if(g["url"].Success){
                string url=ChatLinks.TrimUrl(m.Value);
                ChatLinks.Add(set,url,url,false,Accent,auto:true);
                if(url.Length<m.Length)set.Add(new Run(m.Value.Substring(url.Length)));
            }
            cursor=m.Index+m.Length;
        }
        if(cursor<s.Length)set.Add(new Run(s.Substring(cursor)));
    }
    static string[] Cells(string line){
        string s=line.Trim();
        if(s.StartsWith("|"))s=s.Substring(1);
        if(s.EndsWith("|")&&!s.EndsWith("\\|"))s=s.Substring(0,s.Length-1);
        var cells=new List<string>();var current=new StringBuilder();
        var tokens=Matches(CellToken,s);int next=0;
        for(int i=0;i<s.Length;i++){
            char ch=s[i];
            if(tokens!=null&&next<tokens.Count&&i==tokens[next].Index){
                var token=tokens[next++];
                current.Append(token.Groups["formula"].Success?token.Value:ch=='`'?token.Value.Replace("\\|","|"):"\n");
                i+=token.Length-1;continue;
            }
            if(ch=='\\'&&i+1<s.Length&&s[i+1]=='|'){current.Append('|');i++;continue;}
            if(ch=='|'){cells.Add(current.ToString().Trim());current.Clear();}else current.Append(ch);
        }
        cells.Add(current.ToString().Trim());return cells.ToArray();
    }
    static bool TableStart(string[] lines,int i){
        if(i+1>=lines.Length||!lines[i].Contains("|")||!lines[i+1].Contains("|"))return false;
        var parts=Cells(lines[i+1]);
        return parts.Length>0&&parts.Length<=64 && parts.Length==Cells(lines[i]).Length && parts.All(p=>Regex.IsMatch(p,@"^:?-+:?$"));
    }
    static void AddTable(FlowDocument doc,string[] lines,ref int at,bool preview,ref bool pending){
        var heads=Cells(lines[at]);var align=Cells(lines[at+1]);int cols=heads.Length;
        var rows=new List<string[]>{heads};at+=2;
        for(;at<lines.Length&&lines[at].Contains("|")&&!TableStart(lines,at);at++){
            var row=Cells(lines[at]);
            if(row.Length<2&&cols>1)break;
            if(preview&&at==lines.Length-1)row[row.Length-1]=PreviewLine(row[row.Length-1],ref pending);
            if(row.Length>cols){row[cols-1]=string.Join(" | ",row.Skip(cols-1));}
            Array.Resize(ref row,cols);rows.Add(row);
        }
        var table=new Table{CellSpacing=0,Margin=new Thickness(0,6,0,14),FontSize=14,BorderBrush=Rule,BorderThickness=new Thickness(1)};
        var group=new TableRowGroup();table.RowGroups.Add(group);
        var right=new bool[cols];
        double minimum=0;
        for(int c=0;c<cols;c++){
            right[c]=align[c].EndsWith(":")&&!align[c].StartsWith(":")||!align[c].StartsWith(":")&&rows.Count>1&&c>0&&rows.Skip(1).All(r=>Regex.IsMatch(r[c]??"", @"^\s*[\*`]*[+\-≈~<>￥$约]?\s*\d[\d.,: ]*(?:%|[KMGTP]i?B|ms|秒|个|项|元)?[\*`]*\s*$",RegexOptions.IgnoreCase));
            int size=rows.Take(36).Max(r=>(r[c]??"").Sum(k=>k>127?2:1));
            double weight=Math.Max(8,Math.Min(34,size+3));
            // Short numeric columns should not make an otherwise fitting table scroll.
            minimum+=Math.Max(96,Math.Min(168,7*weight+18));
            table.Columns.Add(new TableColumn{Width=new GridLength(weight,GridUnitType.Star)});
        }
        for(int r=0;r<rows.Count;r++){
            var tr=new TableRow{Background=r==0?Light:r%2==0?Stripe:Brushes.White};
            group.Rows.Add(tr);
            for(int c=0;c<cols;c++){
                var p=Para(0,0);p.LineHeight=22;
                if(r==0)p.FontWeight=FontWeights.SemiBold;
                if(right[c])p.TextAlignment=TextAlignment.Right;
                else if(align[c].StartsWith(":")&&align[c].EndsWith(":"))p.TextAlignment=TextAlignment.Center;
                InlineText(p.Inlines,rows[r][c]??"");
                var cell=new TableCell(p){Padding=new Thickness(cols>5?9:12,7,cols>5?9:12,7),BorderBrush=Rule,BorderThickness=new Thickness(0,r==0?0:1,0,0)};
                tr.Cells.Add(cell);
            }
        }
        if(cols<5)doc.Blocks.Add(table);
        else {
            var inner=new FlowDocument{PagePadding=new Thickness(0),FontFamily=doc.FontFamily,FontSize=14,Foreground=Body,TextAlignment=TextAlignment.Left};
            inner.Blocks.Add(table);
            var box=new RichTextBox(inner){IsReadOnly=true,IsDocumentEnabled=true,IsTabStop=false,BorderThickness=new Thickness(0),Padding=new Thickness(0),Background=Brushes.Transparent,MinWidth=minimum,VerticalScrollBarVisibility=ScrollBarVisibility.Disabled,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled};
            var sc=new ScrollViewer{HorizontalScrollBarVisibility=ScrollBarVisibility.Auto,VerticalScrollBarVisibility=ScrollBarVisibility.Disabled,Content=box,Focusable=true,IsTabStop=true,CanContentScroll=false,HorizontalContentAlignment=HorizontalAlignment.Stretch};
            System.Windows.Automation.AutomationProperties.SetName(sc,"横向表格，可用左右方向键滚动");
            doc.Blocks.Add(new BlockUIContainer(sc){Tag=table,Margin=new Thickness(0,0,0,9)});
        }
    }
    internal static FlowDocument Build(string text){
        bool pending;
        return Render(text,null,false,out pending);
    }
    internal static FlowDocument Render(string text,IDictionary<int,bool> wraps,bool preview,out bool pending){
        pending=false;
        var doc=new FlowDocument{PagePadding=new Thickness(0),FontFamily=new FontFamily("Segoe UI, Microsoft YaHei UI"),FontSize=16,Foreground=Body,TextAlignment=TextAlignment.Left};
        var lines=text.Replace("\r\n","\n").Replace('\r','\n').Split('\n');
        int i=0;
        while(i<lines.Length){
            string raw=lines[i],s=raw.Trim();if(s==""){i++;continue;}
            string fence=MarkdownFence.Open(s);
            if(fence!=null){
                if(i==lines.Length-1){
                    if(preview)pending=true;
                    else{var literal=Para();literal.Inlines.Add(new Run(raw));doc.Blocks.Add(literal);}
                    break;
                }
                string lang=s.Substring(fence.Length).Trim();i++;
                int begin=i;
                while(i<lines.Length&&!MarkdownFence.Closes(lines[i],fence))i++;
                int end=i;
                if(preview&&end==lines.Length&&end>begin){
                    string tail=lines[end-1].Trim();
                    if(tail.Length>0&&tail.Length<fence.Length&&fence.StartsWith(tail,StringComparison.Ordinal)){
                        end--;pending=true;
                    }
                }
                string code=string.Join("\n",lines,begin,end-begin);if(i<lines.Length)i++;
                bool plain=lang==""||Regex.IsMatch(lang,"^(text|txt|plaintext|plain|纯文本)$",RegexOptions.IgnoreCase);
                var bodyBox=PlainBox(code,!plain);
                var frame=BlockPanel(bodyBox,plain?"纯文本":lang,begin,wraps);
                doc.Blocks.Add(new BlockUIContainer(frame){Margin=new Thickness(0,5,0,12),Tag=code});continue;
            }
            if(DisplayFormula(doc,lines,ref i,s))continue;
            if(TableStart(lines,i)){AddTable(doc,lines,ref i,preview,ref pending);continue;}
            i++;
            if(preview&&i==lines.Length){
                raw=PreviewLine(raw,ref pending);
                s=raw.Trim();if(s=="")continue;
            }
            Match h=Heading.Match(s);
            if(h.Success){
                int level=h.Groups[1].Length;
                var title=Para(doc.Blocks.Count==0?0:9,7);title.FontSize=level==1?22:level==2?19:16;
                title.LineHeight=title.FontSize+11;title.FontWeight=FontWeights.SemiBold;
                InlineText(title.Inlines,Regex.Replace(h.Groups[2].Value,@"\s+#+$",""));doc.Blocks.Add(title);continue;
            }
            if(Separator.IsMatch(s)){
                if(doc.Blocks.Count>0){
                    var prev=doc.Blocks.LastBlock as Paragraph;
                    if(prev!=null&&prev.Background!=Light){prev.BorderThickness=new Thickness(0,0,0,1);prev.BorderBrush=Rule;prev.Padding=new Thickness(0,0,0,10);}
                }
                continue;
            }
            Match m=Item.Match(raw);
            if(m.Success){
                var bullet=Para(0,4);int indent=Math.Min(8,m.Groups[1].Length);
                string tag=m.Groups[2].Value;bool numbered=Char.IsDigit(tag[0]);
                double space=numbered?Math.Max(24,tag.Length*9+7):20;
                bullet.Margin=new Thickness(space+indent*7,0,0,4);bullet.TextIndent=-space;
                bullet.Inlines.Add(new Run(numbered?tag+"  ":"•   "){Foreground=Soft,FontWeight=FontWeights.SemiBold});
                InlineText(bullet.Inlines,m.Groups[3].Value);doc.Blocks.Add(bullet);continue;
            }
            var body=Para();
            if(s.StartsWith("> ")){
                body.BorderThickness=new Thickness(3,0,0,0);body.BorderBrush=Rule;body.Padding=new Thickness(12,2,0,2);body.Foreground=Soft;s=s.Substring(2);
            }
            InlineText(body.Inlines,s);doc.Blocks.Add(body);
        }
        if(doc.Blocks.Count==0)doc.Blocks.Add(Para(0,0));
        return doc;
    }
}

