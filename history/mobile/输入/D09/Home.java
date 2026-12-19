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
  static final String SITE="https://chat.example.invalid/";
  static final String HOME="https://home.example.invalid/";
  ValueCallback<Uri[]> file;
  @Override public void onCreate(Bundle saved){
    super.onCreate(saved);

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
        Intent i=new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*");
        i.putExtra(Intent.EXTRA_ALLOW_MULTIPLE,p.getMode()==FileChooserParams.MODE_OPEN_MULTIPLE);
        i.putExtra(Intent.EXTRA_MIME_TYPES,new String[]{"image/*","text/*","application/pdf","application/json",
          "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
          "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
          "application/vnd.openxmlformats-officedocument.presentationml.presentation"});
        try {startActivityForResult(i,8);}catch(Exception ex){file=null;return false;}
        return true;
      }
    });
    web.setWebViewClient(new WebViewClient(){
      @Override public boolean shouldOverrideUrlLoading(WebView v,WebResourceRequest r){
        return !SITE.equals(r.getUrl().toString()) && !HOME.equals(r.getUrl().toString());
      }
      @Override public void onReceivedError(WebView v,WebResourceRequest r,WebResourceError e){
        if(r.isForMainFrame()) v.post(()->Toast.makeText(Home.this,"主机暂时离线，点底部刷新重试。",Toast.LENGTH_LONG).show());
      }
    });
    layout.addView(web,new LinearLayout.LayoutParams(-1,0,1));
    LinearLayout bar=new LinearLayout(this);
    for(String item:new String[]{"站点首页","个人会员","刷新"}){
      TextView v=new TextView(this);
      v.setText(item);v.setGravity(Gravity.CENTER);
      v.setTextColor(0xff275e50);v.setTextSize(13);
      v.setOnClickListener(k->{if(item.equals("刷新")) web.reload();else web.loadUrl(item.equals("站点首页")?HOME:SITE);});
      bar.addView(v,new LinearLayout.LayoutParams(0,(int)(46*getResources().getDisplayMetrics().density),1));
    }
    layout.addView(bar,new LinearLayout.LayoutParams(-1,-2));
    setContentView(layout);
    web.loadUrl(SITE);
  }
  @Override protected void onActivityResult(int req,int result,Intent data){
    if(req==8&&file!=null){
      java.util.ArrayList<Uri> items=new java.util.ArrayList<>();
      if(result==RESULT_OK&&data!=null){
        ClipData clip=data.getClipData();
        if(clip==null){if(data.getData()!=null)items.add(data.getData());}
        else if(clip.getItemCount()<=4){
          for(int n=0;n<clip.getItemCount();n++)items.add(clip.getItemAt(n).getUri());
        }else Toast.makeText(this,"每次最多选 4 个附件",Toast.LENGTH_SHORT).show();
      }
      items.removeIf(u->u==null||!"content".equals(u.getScheme()));
      file.onReceiveValue(items.isEmpty()?null:items.toArray(new Uri[0]));file=null;
    }
    super.onActivityResult(req,result,data);
  }
  @Override protected void onPause(){CookieManager.getInstance().flush();super.onPause();}
  @Override protected void onDestroy(){web.destroy();super.onDestroy();}
}
