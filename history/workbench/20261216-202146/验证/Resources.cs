using System;
using System.IO;
using System.Reflection;
using System.Linq;
class ResourceCheck {
 static int Main(string[] args) {
  var a=Assembly.LoadFile(Path.GetFullPath(args[0]));
  string[] files={"config.toml","Shell.xaml","agent.md","BENCH.png"};
  if(!a.GetManifestResourceNames().OrderBy(x=>x).SequenceEqual(files.OrderBy(x=>x)))return 1;
  Directory.CreateDirectory(args[1]);
  foreach(string n in files)
   using(var src=a.GetManifestResourceStream(n))
   using(var dst=File.Create(Path.Combine(args[1],n)))src.CopyTo(dst);
  return 0;
 }
}
