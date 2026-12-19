package family.xiaoqi.chat;
import android.app.*;
import android.os.Bundle;
import android.net.Uri;
import android.content.*;
import android.widget.*;
import android.view.*;
import android.webkit.*;
import java.net.URI;

public final class Home extends Activity {
  WebView web;
  String base;
  SharedPreferences prefs;
  ValueCallback<Uri[]> file;
  static final String LOCAL="http://127.0.0.1:18747/";
  @Override public void onCreate(Bundle saved){
    super.onCreate(saved);
    prefs=getSharedPreferences("home",0);
    LinearLayout layout=new LinearLayout(this);
    layout.setOrientation(LinearLayout.VERTICAL);
    layout.setBackgroundColor(0xffffffff);
    layout.setOnApplyWindowInsetsListener((v,i)->{
       v.setPadding(i.getSystemWindowInsetLeft(),i.getSystemWindowInsetTop(),i.getSystemWindowInsetRight(),i.getSystemWindowInsetBottom());
       return i.consumeSystemWindowInsets();
    });
    web=new WebView(this);
    WebSettings s=web.getSettings();
    s.setJavaScriptEnabled(true);
    s.setAllowContentAccess(false);
    s.setAllowFileAccess(false);
    s.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
    CookieManager.getInstance().setAcceptThirdPartyCookies(web,false);
    web.setWebChromeClient(new WebChromeClient(){
      @Override public boolean onShowFileChooser(WebView v,ValueCallback<Uri[]> cb,FileChooserParams p){
        if(file!=null) file.onReceiveValue(null);
        file=cb;
        Intent i=new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("text/*");
        try {startActivityForResult(i,8);}catch(Exception ex){file=null;return false;}
        return true;
      }
    });
    web.setWebViewClient(new WebViewClient(){
      @Override public boolean shouldOverrideUrlLoading(WebView v,WebResourceRequest r){
        return base==null || !r.getUrl().toString().startsWith(base);
      }
      @Override public void onReceivedError(WebView v,WebResourceRequest r,WebResourceError e){
        if(r.isForMainFrame()) v.post(()->choose("暂时连不上，请核对家庭站网址并确认主机在线。"));
      }
    });
    layout.addView(web,new LinearLayout.LayoutParams(-1,0,1));
    TextView change=new TextView(this);change.setText("家庭站  ·  更换网址");change.setGravity(Gravity.CENTER);
    change.setTextColor(0xff496c61);change.setTextSize(12);change.setPadding(8,15,8,15);
    change.setOnClickListener(v->choose("仅填写站长提供的 HTTPS 网址。"));
    layout.addView(change,new LinearLayout.LayoutParams(-1,-2));
    setContentView(layout);
    String addr=prefs.getString("base","");
    if(addr.isEmpty()) choose("请填写站长提供的 HTTPS 网址。仅在 USB 调试验收时选择本机。");
    else load(addr);
  }
  void choose(String msg){
    if(isFinishing()||isDestroyed())return;
    EditText box=new EditText(this);box.setSingleLine(true);box.setHint("https://");
    box.setInputType(android.text.InputType.TYPE_CLASS_TEXT|android.text.InputType.TYPE_TEXT_VARIATION_URI);
    if(base!=null&&!base.equals(LOCAL))box.setText(base);
    AlertDialog d=new AlertDialog.Builder(this).setTitle("连接小栖").setMessage(msg).setView(box)
      .setPositiveButton("连接",null).setNegativeButton("取消",null)
      .setNeutralButton("本机验收",(dialog,which)->load(LOCAL)).create();
    d.show();
    d.getButton(-1).setOnClickListener(v->{
      try {
        URI u=new URI(box.getText().toString().trim());
        if(!"https".equals(u.getScheme())||u.getHost()==null||u.getUserInfo()!=null||u.getQuery()!=null||u.getFragment()!=null||
           !(u.getPath().equals("/")||u.getPath().isEmpty()))throw new Exception();
        d.dismiss();load("https://"+u.getRawAuthority()+"/");
      }catch(Exception err){box.setError("请输入完整的 HTTPS 站点根地址");}
    });
  }
  void load(String addr){base=addr;prefs.edit().putString("base",addr).apply();web.loadUrl(addr);}
  @Override protected void onActivityResult(int req,int result,Intent data){
    if(req==8&&file!=null){Uri uri=result==RESULT_OK&&data!=null?data.getData():null;
      file.onReceiveValue(uri!=null&&"content".equals(uri.getScheme())?new Uri[]{uri}:null);file=null;}
    super.onActivityResult(req,result,data);
  }
  @Override protected void onPause(){CookieManager.getInstance().flush();super.onPause();}
  @Override protected void onDestroy(){web.destroy();super.onDestroy();}
}
