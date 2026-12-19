using System;
using System.Collections.Generic;
using System.Text;
using System.Text.RegularExpressions;

// A deliberately small, inert subset of TeX for selectable text. No HTML, file
// references or external renderer. If any command is unknown, keep the source.
internal static class MathText {
    internal const string Pattern=
        @"(?<![A-Za-z0-9_\\:/.])(?:\\\((?:[^\\\r\n`]|\\(?!\))){1,2048}\\\)|\\\[(?:[^\\\r\n`]|\\(?!\])){1,2048}\\\])(?![\\/])"+
        @"|(?<![\\$])\$\$[^$\r\n`]{1,2048}\$\$(?!\$)"+
        @"|(?<![\\$A-Za-z0-9_])\$(?![\s$])[^$\r\n`]{1,2048}(?<![\\\s])\$(?![$A-Za-z0-9_])";
    static readonly Dictionary<string,string> Symbols=Map(
        "times × cdot · div ÷ pm ± mp ∓ ast ∗ circ ∘ degree ° le ≤ leq ≤ ge ≥ geq ≥ ne ≠ neq ≠ approx ≈ equiv ≡ propto ∝ sim ∼ "+
        "infty ∞ sum ∑ prod ∏ int ∫ iint ∬ partial ∂ nabla ∇ forall ∀ exists ∃ in ∈ notin ∉ subset ⊂ subseteq ⊆ supset ⊃ cup ∪ cap ∩ emptyset ∅ "+
        "to → rightarrow → leftarrow ← leftrightarrow ↔ Rightarrow ⇒ Leftarrow ⇐ Leftrightarrow ⇔ implies ⇒ iff ⇔ ldots … dots … cdots ⋯ angle ∠ "+
        "alpha α beta β gamma γ delta δ epsilon ϵ varepsilon ε zeta ζ eta η theta θ lambda λ mu μ nu ν xi ξ pi π rho ρ sigma σ tau τ phi ϕ varphi φ psi ψ omega ω "+
        "Gamma Γ Delta Δ Theta Θ Lambda Λ Xi Ξ Pi Π Sigma Σ Phi Φ Psi Ψ Omega Ω lvert | rvert | vert | parallel ∥");
    static Dictionary<string,string> Map(string text){
        var d=new Dictionary<string,string>(StringComparer.Ordinal);
        var tokens=text.Split(' ');
        for(int i=0;i<tokens.Length;i+=2)d.Add(tokens[i],tokens[i+1]);
        return d;
    }
    const string SupFrom="0123456789+-−=()in",SupTo="⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻⁻⁼⁽⁾ⁱⁿ";
    const string SubFrom="0123456789+-−=()aehiklmnoprstuvx",SubTo="₀₁₂₃₄₅₆₇₈₉₊₋₋₌₍₎ₐₑₕᵢₖₗₘₙₒₚᵣₛₜᵤᵥₓ";
    static string Script(char op,string s){
        string from=op=='^'?SupFrom:SubFrom,to=op=='^'?SupTo:SubTo;
        var b=new StringBuilder();
        foreach(char ch in s){
            int i=from.IndexOf(ch);
            if(i<0)return op+(s.Length==1?s:"("+s+")");
            b.Append(to[i]);
        }
        return b.ToString();
    }
    static bool Letter(char c){return c>='a'&&c<='z'||c>='A'&&c<='Z';}
    static string Wrapped(string s,bool denominator){
        // A flat 1/2a can be read as a/2. Preserve the denominator explicitly.
        if(s.Length==1)return s;
        foreach(char c in s)if(!(denominator?Char.IsDigit(c):Char.IsLetterOrDigit(c))&&c!='.')return "("+s+")";
        return s;
    }
    sealed class Reader {
        internal readonly string Raw;
        internal int At;
        internal Reader(string s){Raw=s;}
        void Spaces(){while(At<Raw.Length&&Char.IsWhiteSpace(Raw[At]))At++;}
        string Group(int depth){
            Spaces();
            if(At==Raw.Length||Raw[At]!='{')return null;
            At++;return Read(depth+1);
        }
        string Control(int depth){
            if(At>=Raw.Length)return null;
            int start=At;
            while(At<Raw.Length&&Letter(Raw[At]))At++;
            if(start==At){
                char c=Raw[At++];
                if(",;: ".IndexOf(c)>=0)return " ";
                if(c=='!')return "";
                return "%$#_{}&|".IndexOf(c)>=0?c.ToString():null;
            }
            string name=Raw.Substring(start,At-start),v;
            if(Symbols.TryGetValue(name,out v))return v;
            switch(name){
                case "quad":case "qquad":return " ";
                case "log":case "sin":case "cos":case "tan":case "lim":case "ln":case "max":case "min":case "exp":return name;
                case "left":case "right":
                    Spaces();return At<Raw.Length&&"()[]|\\".IndexOf(Raw[At])>=0?"":null;
                case "frac":case "dfrac":case "tfrac":
                    string a=Group(depth),b=Group(depth);
                    if(String.IsNullOrEmpty(a)||String.IsNullOrEmpty(b))return null;
                    string fraction=Wrapped(a,false)+"/"+Wrapped(b,true);
                    int next=At;
                    while(next<Raw.Length&&Char.IsWhiteSpace(Raw[next]))next++;
                    bool joined=next<Raw.Length&&(Char.IsLetterOrDigit(Raw[next])||"^_([".IndexOf(Raw[next])>=0);
                    return joined?"("+fraction+")":fraction;
                case "sqrt":
                    v=Group(depth);
                    if(String.IsNullOrEmpty(v))return null;
                    return "√"+(v.Length==1?v:"("+v+")");
                case "text":case "mathrm":case "operatorname":
                    return Group(depth);
            }
            return null;
        }
        internal string Read(int depth){
            if(depth>10)return null;
            var b=new StringBuilder();
            while(At<Raw.Length){
                char ch=Raw[At++];
                if(ch=='}')return depth==0?null:b.ToString().Trim();
                string value;
                if(ch=='\\')value=Control(depth);
                else if(ch=='^'||ch=='_'){
                    Spaces();if(At>=Raw.Length)return null;
                    if(Raw[At]=='{')value=Group(depth);
                    else if(Raw[At]=='\\'){At++;value=Control(depth);}
                    else if(Char.IsLetterOrDigit(Raw[At]))value=Raw[At++].ToString();
                    else return null;
                    if(String.IsNullOrEmpty(value))return null;
                    value=Script(ch,value);
                }else if(ch=='{'||ch=='$'||ch=='#'||ch=='&'||ch=='%'||Char.IsControl(ch))return null;
                else value=ch.ToString();
                if(value==null)return null;
                b.Append(value);
            }
            return depth==0?b.ToString().Trim():null;
        }
    }
    static readonly Regex Space=new Regex(@"\s+",RegexOptions.CultureInvariant,TimeSpan.FromMilliseconds(25));
    static readonly Regex Operator=new Regex(@"<=|>=|[=×÷≠≈≤≥±→⇒↔⇔]|(?<=[\p{L}\p{N})])(?<![0-9][eE])[+\-−](?=[\p{L}\p{N}(√])",RegexOptions.CultureInvariant,TimeSpan.FromMilliseconds(25));
    static string Spaced(Match m){
        switch(m.Value){
            case "-":return " − ";
            case "<=":return " ≤ ";
            case ">=":return " ≥ ";
            default:return " "+m.Value+" ";
        }
    }
    internal static string Format(string token){
        bool dollar=token[0]=='$'&&token[1]!='$';
        int trim=dollar?1:2;
        if(token.Length<=trim*2||token.Length>2052)return null;
        string body=token.Substring(trim,token.Length-2*trim).Trim();
        if(body.Length==0||body.Length>2048)return null;
        // A matched pair of dollar signs is ambiguous in prose and prices.
        if(dollar&&body.Length>1&&body.IndexOfAny(new[]{'\\','^','_','+','-','=','/','*','<','>','(',')','×','±'})<0)return null;
        string plain=new Reader(body).Read(0);
        if(String.IsNullOrWhiteSpace(plain))return null;
        try{return Space.Replace(Operator.Replace(plain,Spaced)," ").Trim();}
        catch(RegexMatchTimeoutException){return null;}
    }
}
