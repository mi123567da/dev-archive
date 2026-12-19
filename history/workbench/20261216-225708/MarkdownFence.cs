internal static class MarkdownFence {
    internal static string Open(string line){
        string s=line.TrimStart();
        if(s.Length<3 || (s[0]!='`' && s[0]!='~'))return null;
        int n=1;
        while(n<s.Length && s[n]==s[0])n++;
        if(n<3 || (s[0]=='`' && s.IndexOf('`',n)>=0))return null;
        return s.Substring(0,n);
    }
    internal static bool Closes(string line,string fence){
        string s=line.Trim();
        if(s.Length<fence.Length)return false;
        foreach(char c in s)if(c!=fence[0])return false;
        return true;
    }
}
