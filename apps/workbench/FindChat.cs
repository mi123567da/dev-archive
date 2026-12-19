using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;

public sealed partial class Shell {
    ChatFinder chatFinder;

    internal void SetupFindChat() {
        Window.PreviewKeyDown -= FindChatShortcut;
        Window.PreviewKeyDown += FindChatShortcut;
    }

    void FindChatShortcut(object sender, KeyEventArgs e) {
        if (!e.Handled && FindChatKey(e.Key,e.KeyboardDevice.Modifiers,e.IsRepeat)) e.Handled=true;
    }
    bool FindChatKey(Key key,ModifierKeys modifiers,bool repeat) {
        if (key!=Key.F || modifiers!=ModifierKeys.Control || !F<Grid>("Conversation").IsVisible ||
            (chatFinder!=null && chatFinder.Composing)) return false;
        if (!repeat) FindInChat();
        return true;
    }

    internal async void FindInChat() {
        if(visible.OlderCursor!=""&&!await ReadAllPages(visible))return;
        if (!F<Grid>("Conversation").IsVisible) return;
        if (chatFinder!=null && !chatFinder.Current) chatFinder.Close(false);
        if (chatFinder==null) chatFinder=new ChatFinder(this);
        chatFinder.FocusQuery();
    }

    internal void CloseFindChat() {
        if (chatFinder!=null) chatFinder.Close(false);
    }

    // For global handlers which need to leave editing keys to the focused text field.
    bool FindChatHasFocus { get { return chatFinder!=null && chatFinder.Bar.IsKeyboardFocusWithin; } }

    // No edits to the bubble, its document, its selection, or its descendants.
    sealed class FindOutline : Adorner {
        readonly Brush tint=new SolidColorBrush(Color.FromArgb(30,238,158,61));
        readonly Pen line=new Pen(new SolidColorBrush(Color.FromArgb(207,188,85,41)),1.4);
        internal FindOutline(FrameworkElement frame) : base(frame) {
            IsHitTestVisible=false;
            Focusable=false;
            tint.Freeze(); line.Freeze();
        }
        protected override void OnRender(DrawingContext dc) {
            Size size=AdornedElement.RenderSize;
            if (size.Width>2 && size.Height>2)
                dc.DrawRoundedRectangle(tint,line,new Rect(1,1,size.Width-2,size.Height-2),9,9);
        }
    }

    sealed class ChatFinder {
        readonly Shell shell;
        readonly Job job;
        readonly ScrollViewer view;
        readonly Grid conversation;
        readonly Canvas overlay=new Canvas { ClipToBounds=true };
        readonly Border spacer=new Border { Height=34,IsHitTestVisible=false };
        readonly UIElement previous;
        readonly DispatcherTimer timer;
        internal readonly Border Bar;
        readonly TextBox query;
        readonly TextBlock hint,count;
        readonly Button up,down;
        internal bool Composing { get; private set; }
        bool closed,scanning,dirty;
        int revision,childCount,pendingStep,showVersion;
        int index=-1;
        string term="";
        List<Hit> hits=new List<Hit>();
        readonly Dictionary<Border,Hit> cache=new Dictionary<Border,Hit>();
        AdornerLayer layer;
        FindOutline outline;

        internal bool Current {
            get { return !closed && shell.visible==job && conversation.IsVisible; }
        }
        internal ChatFinder(Shell owner) {
            shell=owner; job=owner.visible;
            previous=Keyboard.FocusedElement as UIElement;
            view=shell.F<ScrollViewer>("Feed");
            conversation=shell.F<Grid>("Conversation");
            var ink=shell.ColorOf("#635C55");
            var body=new DockPanel { LastChildFill=true };
            Bar=new Border {
                Name="FindChatBar", Background=shell.ColorOf("#FAF8F5"), BorderBrush=shell.ColorOf("#DED7CE"),
                BorderThickness=new Thickness(1), CornerRadius=new CornerRadius(11), Padding=new Thickness(10,4,4,4),
                Child=body, SnapsToDevicePixels=true
            };
            var close=Tool("FindChatClose","关闭查找","Esc","M5,5 L15,15 M15,5 L5,15");
            up=Tool("FindChatPrevious","上一条","Shift+Enter","M5,12 L10,7 15,12");
            down=Tool("FindChatNext","下一条","Enter","M5,8 L10,13 15,8");
            foreach (var b in new[]{close,down,up}) {
                DockPanel.SetDock(b,Dock.Right);
                body.Children.Add(b);
            }
            close.Click+=delegate { Close(true); };
            up.Click+=delegate { Step(-1); };
            down.Click+=delegate { Step(1); };
            count=new TextBlock { Name="FindChatCount",Foreground=ink,FontSize=12,
                Margin=new Thickness(5,0,6,0),VerticalAlignment=VerticalAlignment.Center };
            DockPanel.SetDock(count,Dock.Right);
            body.Children.Add(count);
            body.Children.Add(shell.Icon("M15,9 A6,6 0 1 1 3,9 A6,6 0 1 1 15,9 M13.5,13.5 L18,18","#786F67"));
            var field=new Grid { Margin=new Thickness(6,0,0,0) };
            hint=new TextBlock { Text="在当前对话中查找",Foreground=shell.ColorOf("#756E67"),FontSize=13,
                IsHitTestVisible=false,VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(2,0,0,0),
                TextTrimming=TextTrimming.CharacterEllipsis };
            query=new TextBox { Name="FindChatQuery",FontSize=14,BorderThickness=new Thickness(0),
                Background=Brushes.Transparent,VerticalContentAlignment=VerticalAlignment.Center,
                IsUndoEnabled=false,AcceptsReturn=false,MinWidth=0,Padding=new Thickness(0) };
            AutomationProperties.SetName(query,"在当前对话中查找");
            AutomationProperties.SetAcceleratorKey(query,"Ctrl+F");
            field.Children.Add(hint); field.Children.Add(query); body.Children.Add(field);
            // A clipped, zero-desired-size overlay in the feed's own grid cell. It can
            // neither resize the conversation nor overlap the header or the composer.
            Grid.SetRow(overlay,Grid.GetRow(view));
            Grid.SetColumn(overlay,Grid.GetColumn(view));
            Panel.SetZIndex(overlay,20);
            Canvas.SetRight(Bar,19); Canvas.SetTop(Bar,5);
            overlay.Children.Add(Bar);
            SizeBar();
            conversation.Children.Add(overlay);
            // The first bubble cannot scroll above offset zero. Leave clearance in
            // the host, outside the job's list, without modifying any message.
            if (job.Messages.Parent==shell.F<StackPanel>("Messages")) {
                shell.F<StackPanel>("Messages").Children.Insert(0,spacer);
                if (view.VerticalOffset>0) view.ScrollToVerticalOffset(view.VerticalOffset+spacer.Height);
            }

            timer=new DispatcherTimer(DispatcherPriority.Background,shell.Window.Dispatcher);
            timer.Tick+=Tick;
            query.TextChanged+=delegate {
                hint.Visibility=query.Text.Length==0 ? Visibility.Visible : Visibility.Hidden;
                if (!Composing) NewTerm();
            };
            TextCompositionManager.AddPreviewTextInputStartHandler(query,delegate(object s,TextCompositionEventArgs e) {
                if (e.TextComposition.AutoComplete==TextCompositionAutoComplete.Off) Composing=true;
            });
            TextCompositionManager.AddPreviewTextInputUpdateHandler(query,delegate { Composing=true; });
            TextCompositionManager.AddPreviewTextInputHandler(query,delegate { FinishComposition(); });
            query.LostKeyboardFocus+=delegate { FinishComposition(); };
            Bar.PreviewKeyDown+=BarKey;
            shell.Window.KeyDown+=EscapeOutside;
            shell.Window.Closed+=WindowClosed;
            view.SizeChanged+=Resized;
            view.IsVisibleChanged+=VisibilityChanged;
            job.Messages.Unloaded+=Detached;
            job.Messages.LayoutUpdated+=LayoutChanged;
            job.Messages.AddHandler(TextBoxBase.TextChangedEvent,new TextChangedEventHandler(Changed),true);
            job.Messages.AddHandler(ButtonBase.ClickEvent,new RoutedEventHandler(BodyViewChanged),true);
            childCount=job.Messages.Children.Count;
            Counter();
        }

        Button Tool(string name,string label,string key,string path) {
            var b=new Button { Name=name,Content=shell.Icon(path,"#5D554E"),ToolTip=label+"  "+key,
                Width=29,Height=29,Padding=new Thickness(3),Background=Brushes.Transparent };
            AutomationProperties.SetName(b,label);
            AutomationProperties.SetAcceleratorKey(b,key);
            return b;
        }
        void SizeBar() { Bar.Width=Math.Max(0,Math.Min(374,view.ActualWidth-30)); }
        void Resized(object s, SizeChangedEventArgs e) { SizeBar(); }
        void VisibilityChanged(object s, DependencyPropertyChangedEventArgs e) {
            // WPF is walking the conversation's visual children here. Removing
            // the overlay synchronously would invalidate Grid.GetVisualChild.
            if (!view.IsVisible) view.Dispatcher.BeginInvoke(DispatcherPriority.Loaded,
                new Action(delegate { Close(false); }));
        }
        void WindowClosed(object s,EventArgs e) { Close(false); }
        void Detached(object s,RoutedEventArgs e) { if (!Current || !job.Messages.IsLoaded) Close(false); }
        void LayoutChanged(object s,EventArgs e) {
            if (!Current) { Close(false); return; }
            if (job.Messages.Children.Count==childCount) return;
            if (job.Messages.Children.Count<childCount) cache.Clear();
            childCount=job.Messages.Children.Count;
            RefreshSoon();
        }
        void Changed(object s,TextChangedEventArgs e) { RefreshSoon(); }
        void BodyViewChanged(object s,RoutedEventArgs e) {
            // Switching an answer between rendered and plain text replaces
            // frame.Child without changing the number of messages.
            var b=e.OriginalSource as Button;
            if (b!=null && b.Parent is StackPanel && ((StackPanel)b.Parent).Parent is DockPanel)
                RefreshSoon();
        }
        internal void FocusQuery() {
            if (closed || Composing) return;
            if (!query.IsLoaded) {
                query.Dispatcher.BeginInvoke(DispatcherPriority.Loaded,new Action(delegate {
                    if (Current && !Composing) { query.Focus(); query.SelectAll(); }
                }));
            } else { query.Focus(); query.SelectAll(); }
        }
        void FinishComposition() {
            if (!Composing) return;
            Composing=false;
            if (!closed) NewTerm();
        }
        void BarKey(object sender,KeyEventArgs e) {
            if (!e.Handled && HandleKey(e.Key,e.KeyboardDevice.Modifiers,e.OriginalSource==query)) e.Handled=true;
        }
        internal bool HandleKey(Key key,ModifierKeys mods,bool inQuery) {
            if (Composing || !Current) return false;
            if (key==Key.Escape && mods==ModifierKeys.None) { Close(true); return true; }
            if (key!=Key.Return || !inQuery || (mods!=ModifierKeys.None && mods!=ModifierKeys.Shift)) return false;
            Step(mods==ModifierKeys.Shift ? -1 : 1);
            return true;
        }
        void EscapeOutside(object sender,KeyEventArgs e) {
            if (!e.Handled && !Composing && e.Key==Key.Escape && e.KeyboardDevice.Modifiers==ModifierKeys.None) {
                e.Handled=true; Close(false);
            }
        }
        internal void Close(bool restore) {
            if (closed) return;
            bool focus=restore && Current && Bar.IsKeyboardFocusWithin;
            closed=true; revision++;
            timer.Stop(); timer.Tick-=Tick;
            shell.Window.Closed-=WindowClosed;
            shell.Window.KeyDown-=EscapeOutside;
            view.SizeChanged-=Resized;
            view.IsVisibleChanged-=VisibilityChanged;
            job.Messages.Unloaded-=Detached;
            job.Messages.LayoutUpdated-=LayoutChanged;
            job.Messages.RemoveHandler(TextBoxBase.TextChangedEvent,new TextChangedEventHandler(Changed));
            job.Messages.RemoveHandler(ButtonBase.ClickEvent,new RoutedEventHandler(BodyViewChanged));
            RemoveOutline();
            hits.Clear(); cache.Clear(); term="";
            query.Clear();
            if (shell.chatFinder==this) shell.chatFinder=null;
            conversation.Children.Remove(overlay);
            var parent=spacer.Parent as Panel;
            if (parent!=null) {
                double before=view.VerticalOffset;
                parent.Children.Remove(spacer);
                if (shell.visible==job && view.IsVisible && before>0)
                    view.ScrollToVerticalOffset(Math.Max(0,before-spacer.Height));
            }
            if (focus) {
                if (previous!=null && previous.IsVisible && previous.IsEnabled && previous.Focusable &&
                    System.Windows.Window.GetWindow(previous)==shell.Window) previous.Focus();
                else shell.Input.Focus();
            }
        }

        void NewTerm() {
            if (closed) return;
            string value=String.IsNullOrWhiteSpace(query.Text) ? "" : query.Text;
            if (term==value) return;
            term=value; revision++; pendingStep=0; scanning=dirty=false;
            timer.Stop(); cache.Clear(); hits.Clear(); index=-1;
            RemoveOutline(); Counter(term.Length>0);
            if (term.Length>0) Schedule(100);
        }
        void Schedule(int ms) {
            timer.Interval=TimeSpan.FromMilliseconds(ms);
            timer.Start();
        }
        // Coalesce streamed render events without indefinitely postponing a search.
        void RefreshSoon() {
            if (closed || term.Length==0) return;
            dirty=true;
            if (!scanning && !timer.IsEnabled) Schedule(140);
        }
        sealed class Hit {
            internal Border Frame;
            internal object Stamp;
            internal Block Block;
            internal TextBox Box;
            internal int Offset=-1;
        }
        static TextBox PlainBox(Border frame) {
            // The Markdown plain-text toggle replaces the answer with a PanelBox.
            var panel=frame.Child as Border;
            var stack=panel==null ? null : panel.Child as StackPanel;
            if (stack==null || stack.Children.Count==0) return null;
            return stack.Children[stack.Children.Count-1] as TextBox;
        }
        static string BlockText(Block block) {
            // Fences store the original code in Tag. Wide tables use an embedded viewer.
            var code=block.Tag as string;
            if (code!=null) return code;
            var paragraph=block as Paragraph;
            if (paragraph!=null) {
                var run=paragraph.Inlines.FirstInline as Run;
                if (run!=null && run.NextInline==null) return run.Text;
            }
            var text=block.Tag as Table ?? block;
            return new TextRange(text.ContentStart,text.ContentEnd).Text;
        }
        async void Tick(object sender,EventArgs e) {
            timer.Stop();
            if (!Current || term.Length==0 || scanning) return;
            int version=revision;
            string key=term;
            scanning=true; dirty=false;
            var result=new List<Hit>();
            var watch=Stopwatch.StartNew();
            var rows=job.Messages.Children;
            int n=rows.Count;
            try {
                for (int i=0;i<n && i<rows.Count;i++) {
                    if (watch.ElapsedMilliseconds>=6) {
                        await Dispatcher.Yield(DispatcherPriority.Background);
                        if (version!=revision || !Current || i>=rows.Count) return;
                        watch.Restart();
                    }
                    var row=rows[i] as DockPanel;
                    if (row==null || row.Children.Count==0) continue;
                    var frame=row.Children[row.Children.Count-1] as Border;
                    if (frame==null) continue;
                    var answer=frame.Child as Answer;
                    // Only right-aligned text bubbles are user messages. Skip error
                    // notices, agent activity, buttons, image rows and input drafts.
                    var box=row.HorizontalAlignment==HorizontalAlignment.Right ? frame.Child as TextBox : PlainBox(frame);
                    if (answer==null && box==null) continue;
                    object stamp=answer!=null ? (object)answer.Document : box.Text;
                    Hit entry;
                    if (!cache.TryGetValue(frame,out entry) || entry.Box!=box || !Object.ReferenceEquals(stamp,entry.Stamp)) {
                        entry=new Hit { Frame=frame,Stamp=stamp,Box=box };
                        if (answer==null) entry.Offset=((string)stamp).IndexOf(key,StringComparison.OrdinalIgnoreCase);
                        else {
                            var doc=(FlowDocument)stamp;
                            for (Block b=doc.Blocks.FirstBlock; b!=null; b=b.NextBlock) {
                                if (watch.ElapsedMilliseconds>=6) {
                                    await Dispatcher.Yield(DispatcherPriority.Background);
                                    if (version!=revision || !Current) return;
                                    watch.Restart();
                                }
                                entry.Offset=BlockText(b).IndexOf(key,StringComparison.OrdinalIgnoreCase);
                                if (entry.Offset>=0) { entry.Block=b; break; }
                            }
                        }
                        // If streaming outpaces a long scan, publish that snapshot's
                        // frame but never retain pointers into its obsolete document.
                        if (answer!=null && answer.Document!=stamp) {
                            dirty=true;
                            cache.Remove(frame);
                            entry.Stamp=null; entry.Block=null;
                        } else cache[frame]=entry;
                    }
                    if (entry.Offset>=0) result.Add(entry);
                }
                if (version!=revision || !Current) return;
                Border keep=index<0 ? null : hits[index].Frame;
                hits=result;
                index=keep==null ? -1 : hits.FindIndex(h=>h.Frame==keep);
                bool move=index<0 || pendingStep!=0;
                if (hits.Count>0) {
                    if (index<0) index=pendingStep<0 ? hits.Count-1 : 0;
                    else index=(index+pendingStep+hits.Count)%hits.Count;
                }
                pendingStep=0;
                Counter();
                if (move || (index>=0 && outline==null)) ShowCurrent();
            } finally {
                if (version==revision) {
                    scanning=false;
                    if (dirty && Current) Schedule(100);
                }
            }
        }
        void Counter(bool pending=false) {
            count.Text=term.Length==0 ? "" : pending ? "…" : (index+1)+" / "+hits.Count;
            count.Foreground=shell.ColorOf(pending || hits.Count>0 ? "#625C55" : "#B03322");
            AutomationProperties.SetName(count,term.Length==0 ? "" : pending ? "正在查找" : hits.Count==0 ? "无匹配消息" :
                "第 "+(index+1)+" 条，共 "+hits.Count+" 条匹配消息");
            up.IsEnabled=down.IsEnabled=hits.Count>0;
        }
        void Step(int direction) {
            if (!Current || term.Length==0 || Composing) return;
            if (timer.IsEnabled || scanning) {
                pendingStep=direction;
                if (!scanning) Tick(this,EventArgs.Empty);
            } else if (hits.Count>0) {
                index=(index+direction+hits.Count)%hits.Count;
                Counter(); ShowCurrent();
            }
            query.Focus();
        }
        void RemoveOutline() {
            showVersion++;
            if (outline!=null) layer.Remove(outline);
            outline=null; layer=null;
        }
        void ShowCurrent() {
            RemoveOutline();
            if (index<0) return;
            var selected=hits[index];
            int request=showVersion;
            // Let the pending layout and the shell's queued follow-to-bottom finish first.
            view.Dispatcher.BeginInvoke(DispatcherPriority.ContextIdle,new Action(delegate {
                if (!Current || request!=showVersion || index<0 || hits[index]!=selected || !view.IsAncestorOf(selected.Frame)) return;
                var frame=selected.Frame;
                layer=AdornerLayer.GetAdornerLayer(frame);
                if (layer!=null) {
                    outline=new FindOutline(frame);
                    layer.Add(outline);
                }
                double y=frame.TranslatePoint(new Point(),view).Y+view.VerticalOffset;
                double lead=Bar.ActualHeight+14;
                double space=Math.Max(0,view.ViewportHeight-lead-12);
                if (frame.ActualHeight>space) {
                    y+=Location(selected);
                    y-=lead+space*.32;
                } else y-=lead+(space-frame.ActualHeight)/2;
                view.ScrollToVerticalOffset(Math.Max(0,Math.Min(view.ScrollableHeight,y)));
            }));
        }
        // Formatting markers count as symbols to TextPointer but not to TextRange.Text.
        static TextPointer InParagraph(Paragraph paragraph,int offset) {
            for (var p=paragraph.ContentStart;p!=null && p.CompareTo(paragraph.ContentEnd)<0;
                 p=p.GetNextContextPosition(LogicalDirection.Forward)) {
                int length=p.GetTextRunLength(LogicalDirection.Forward);
                if (length>offset) return p.GetPositionAtOffset(offset,LogicalDirection.Forward);
                offset-=length;
            }
            return paragraph.ContentStart;
        }
        // Locate text within tall messages without moving a caret or selecting text.
        static double Location(Hit hit) {
            try {
                if (hit.Box!=null && hit.Box.IsLoaded && hit.Offset<hit.Box.Text.Length) {
                    Rect line=hit.Box.GetRectFromCharacterIndex(hit.Offset);
                    if (!line.IsEmpty) return hit.Box.TranslatePoint(line.TopLeft,hit.Frame).Y;
                }
                var answer=hit.Frame.Child as Answer;
                if (answer!=null && answer.Document==hit.Stamp && hit.Block!=null) {
                    var embedded=hit.Block as BlockUIContainer;
                    if (embedded!=null && embedded.Child!=null && hit.Frame.IsAncestorOf(embedded.Child))
                        return embedded.Child.TranslatePoint(new Point(),hit.Frame).Y;
                    var para=hit.Block as Paragraph;
                    TextPointer p=para==null ? hit.Block.ContentStart : InParagraph(para,hit.Offset);
                    if (p!=null && p.HasValidLayout) {
                        Rect line=p.GetCharacterRect(LogicalDirection.Forward);
                        if (!line.IsEmpty) return line.Top;
                    }
                }
            } catch (InvalidOperationException) { /* Layout changed while the message was streaming. */ }
            return 0;
        }
    }
}
