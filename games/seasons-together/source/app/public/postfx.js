// WebGL post-processing layer.
// The 2D game canvas is uploaded as a texture each frame and composited back
// with bloom (bright-pass + separable blur), ink-wash vignette and colour
// grading. Falls back to passthrough (no-op) whenever WebGL2 is unavailable,
// the context is lost, or performance/reduced-motion mode is active.

const VERT = `#version 300 es
in vec2 aPos;
out vec2 vUv;
void main(){vUv=aPos*.5+.5;gl_Position=vec4(aPos,0.,1.);}`;

// Pass 2 fragment: composite bloom over the scene + grade.
const FRAG_COMPOSITE = `#version 300 es
precision highp float;
in vec2 vUv;
out vec4 outColor;
uniform sampler2D uScene;
uniform sampler2D uBloom;
uniform float uBloomIntensity;
uniform float uVignette;
uniform float uInkWash;
uniform float uWarmth;
uniform float uSaturation;
uniform float uTime;

// filmic-ish soft tone curve, tuned for the game's warm palette
vec3 grade(vec3 c,float sat,float warm){
  float l=dot(c,vec3(.2126,.7152,.0722));
  c=mix(vec3(l),c,sat);
  // warm shadows / cool-less highlights: gentle split tone
  c+=vec3(warm*.03,warm*.008,-warm*.02)*(1.-l);
  return c;
}
void main(){
  vec3 scene=texture(uScene,vUv).rgb;
  vec3 bloom=texture(uBloom,vUv).rgb;
  // Keep detail in snow, white robes and hit effects while retaining the halo on dark ground.
  vec3 c=scene+bloom*uBloomIntensity*(1.-scene);
  // ink-wash vignette: darkened, slightly desaturated edges like paper shading
  vec2 d=vUv-.5;
  float vig=1.-dot(d,d)*uVignette;
  float inkEdge=smoothstep(.18,.62,dot(d,d)*2.2);
  c=grade(c,uSaturation,uWarmth);
  c*=vig;
  c=mix(c,c*vec3(.86,.87,.9),inkEdge*uInkWash);
  // subtle animated paper grain
  float grain=fract(sin(dot(vUv*vec2(1266.7,913.2)+uTime,vec2(12.9898,78.233)))*43758.5453)-.5;
  c+=grain*.012;
  outColor=vec4(c,1.);
}`;

// Pass 1a fragment: bright-pass extract (downsampled).
const FRAG_BRIGHT = `#version 300 es
precision mediump float;
in vec2 vUv;
out vec4 outColor;
uniform sampler2D uScene;
uniform float uThreshold;
void main(){
  vec3 c=texture(uScene,vUv).rgb;
  float l=dot(c,vec3(.2126,.7152,.0722));
  float k=smoothstep(uThreshold,uThreshold+.22,l);
  outColor=vec4(c*k,1.);
}`;

// Pass 1b/1c fragment: separable gaussian blur.
const FRAG_BLUR = `#version 300 es
precision mediump float;
in vec2 vUv;
out vec4 outColor;
uniform sampler2D uTex;
uniform vec2 uDir; // texel step * direction
void main(){
  vec3 sum=texture(uTex,vUv).rgb*.227027;
  sum+=texture(uTex,vUv+uDir*1.3846).rgb*.316216;
  sum+=texture(uTex,vUv-uDir*1.3846).rgb*.316216;
  sum+=texture(uTex,vUv+uDir*3.2307).rgb*.070270;
  sum+=texture(uTex,vUv-uDir*3.2307).rgb*.070270;
  outColor=vec4(sum,1.);
}`;

// A software GL implementation still advertises WebGL2. Copying a live
// canvas through bloom and back each frame is especially costly there.
// Probe off-screen before committing the game's only visible canvas to GL.
function hardwarePostFX(){
  const probe=document.createElement('canvas');
  probe.width=probe.height=1;
  let gl;
  try{
    gl=probe.getContext('webgl2',{failIfMajorPerformanceCaveat:true,antialias:false});
    if(!gl)return false;
    const info=gl.getExtension('WEBGL_debug_renderer_info');
    // Classify locally. No renderer strings leave this function.
    const kind=info?gl.getParameter(info.UNMASKED_RENDERER_WEBGL):gl.getParameter(gl.RENDERER);
    return !/swiftshader|llvmpipe|softpipe|software rasterizer|microsoft basic render|\bwarp\b/i.test(kind);
  }catch{return false;}
  finally{gl?.getExtension('WEBGL_lose_context')?.loseContext();}
}
function createPostFX(sourceCanvas){
  const gl=sourceCanvas.getContext('webgl2',{premultipliedAlpha:false,preserveDrawingBuffer:true,antialias:false});
  if(!gl)return null;
  const compile=(type,src)=>{
    const s=gl.createShader(type);gl.shaderSource(s,src);gl.compileShader(s);
    if(!gl.getShaderParameter(s,gl.COMPILE_STATUS)){console.warn('[postfx] shader:',gl.getShaderInfoLog(s));return null;}
    return s;
  };
  const program=(fs)=>{
    const p=gl.createProgram();
    const vs=compile(gl.VERTEX_SHADER,VERT),fs2=compile(gl.FRAGMENT_SHADER,fs);
    if(!vs||!fs2)return null;
    gl.attachShader(p,vs);gl.attachShader(p,fs2);gl.linkProgram(p);
    if(!gl.getProgramParameter(p,gl.LINK_STATUS)){console.warn('[postfx] link:',gl.getProgramInfoLog(p));return null;}
    return p;
  };
  const pComposite=program(FRAG_COMPOSITE),pBright=program(FRAG_BRIGHT),pBlur=program(FRAG_BLUR);
  if(!pComposite||!pBright||!pBlur)return null;
  const vao=gl.createVertexArray();gl.bindVertexArray(vao);
  const buf=gl.createBuffer();gl.bindBuffer(gl.ARRAY_BUFFER,buf);
  gl.bufferData(gl.ARRAY_BUFFER,new Float32Array([-1,-1,3,-1,-1,3]),gl.STATIC_DRAW);
  const loc=gl.getAttribLocation(pComposite,'aPos');
  gl.enableVertexAttribArray(loc);gl.vertexAttribPointer(loc,2,gl.FLOAT,false,0,0);
  const makeTex=(w,h)=>{
    const t=gl.createTexture();gl.bindTexture(gl.TEXTURE_2D,t);
    gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA8,w,h,0,gl.RGBA,gl.UNSIGNED_BYTE,null);
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MAG_FILTER,gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_S,gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE);
    return t;
  };
  const makeFbo=(w,h)=>{
    const f=gl.createFramebuffer();gl.bindFramebuffer(gl.FRAMEBUFFER,f);
    const t=makeTex(w,h);gl.framebufferTexture2D(gl.FRAMEBUFFER,gl.COLOR_ATTACHMENT0,gl.TEXTURE_2D,t,0);
    return {fbo:f,tex:t,w,h};
  };
  let scene=null,brightA=null,brightB=null;
  let sceneTex=gl.createTexture();
  const uniform=(p,n)=>gl.getUniformLocation(p,n);
  // passthrough mode: skip bright/blur passes, composite the scene straight to
  // the screen (used for performance mode). Keeps the WebGL path alive so the
  // canvas never ends up with no presenter at all.
  let passthrough=false;
  // tunables — warm palette, restrained bloom, ink-wash edges
  const params={
    bloomIntensity:.55,
    threshold:.62,
    vignette:.55,
    inkWash:.28,
    warmth:.8,
    saturation:1.08,
  };
  const api={
    ok:true,
    params,
    resize(w,h){
      w=Math.max(2,w|0);h=Math.max(2,h|0);
      const mk=()=>{ // allocate quarter-res bloom chain
        const bw=Math.max(2,w>>2),bh=Math.max(2,h>>2);
        brightA&&gl.deleteFramebuffer(brightA.fbo);brightB&&gl.deleteFramebuffer(brightB.fbo);
        brightA=makeFbo(bw,bh);brightB=makeFbo(bw,bh);
      };
      if(!scene){scene=makeFbo(w,h);mk();}
      else{
        if(scene.w!==w||scene.h!==h){
          gl.deleteFramebuffer(scene.fbo);scene=makeFbo(w,h);mk();
        }
      }
      gl.bindTexture(gl.TEXTURE_2D,sceneTex);
      gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA8,w,h,0,gl.RGBA,gl.UNSIGNED_BYTE,null);
      gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MAG_FILTER,gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_S,gl.CLAMP_TO_EDGE);
      gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE);
    },
    // Read the finished 2D frame into sceneTex, run bright→blur→composite to screen.
    // srcCanvas must be the 2D surface the game actually drew into (fxSurface) —
    // uploading the visible canvas (which now owns the WebGL context) yields garbage.
    process(timeSec, srcCanvas){
      const src = srcCanvas || sourceCanvas;
      const w=src.width,h=src.height;
      if(w<2||h<2)return;
      api.resize(w,h);
      gl.activeTexture(gl.TEXTURE0);
      gl.bindTexture(gl.TEXTURE_2D,sceneTex);
      gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL,true);
      gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA8,gl.RGBA,gl.UNSIGNED_BYTE,src);
      gl.disable(gl.BLEND);
      gl.bindVertexArray(vao);
      if(passthrough){
        // Straight to screen: no bright/blur passes, no grade overhead beyond
        // a single composite draw.
        gl.bindFramebuffer(gl.FRAMEBUFFER,null);
        gl.viewport(0,0,w,h);
        gl.useProgram(pComposite);
        gl.activeTexture(gl.TEXTURE0);gl.bindTexture(gl.TEXTURE_2D,sceneTex);
        gl.uniform1i(uniform(pComposite,'uScene'),0);
        gl.activeTexture(gl.TEXTURE1);gl.bindTexture(gl.TEXTURE_2D,brightA.tex);
        gl.uniform1i(uniform(pComposite,'uBloom'),1);
        gl.uniform1f(uniform(pComposite,'uBloomIntensity'),0);
        gl.uniform1f(uniform(pComposite,'uVignette'),params.vignette*.5);
        gl.uniform1f(uniform(pComposite,'uInkWash'),0);
        gl.uniform1f(uniform(pComposite,'uWarmth'),0);
        gl.uniform1f(uniform(pComposite,'uSaturation'),1);
        gl.uniform1f(uniform(pComposite,'uTime'),timeSec%10);
        gl.drawArrays(gl.TRIANGLES,0,3);
        return;
      }
      // bright-pass at quarter res
      gl.viewport(0,0,brightA.w,brightA.h);
      gl.bindFramebuffer(gl.FRAMEBUFFER,brightA.fbo);
      gl.useProgram(pBright);
      gl.uniform1i(uniform(pBright,'uScene'),0);
      gl.uniform1f(uniform(pBright,'uThreshold'),params.threshold);
      gl.drawArrays(gl.TRIANGLES,0,3);
      // blur H then V
      gl.useProgram(pBlur);
      gl.uniform1i(uniform(pBlur,'uTex'),0);
      for(const [src,dst,dir] of [[brightA,brightB,[1/brightA.w,0]],[brightB,brightA,[0,1/brightA.h]]]){
        gl.bindFramebuffer(gl.FRAMEBUFFER,dst.fbo);
        gl.activeTexture(gl.TEXTURE0);
        gl.bindTexture(gl.TEXTURE_2D,src.tex);
        gl.uniform2f(uniform(pBlur,'uDir'),dir[0],dir[1]);
        gl.drawArrays(gl.TRIANGLES,0,3);
      }
      // composite to screen
      gl.bindFramebuffer(gl.FRAMEBUFFER,null);
      gl.viewport(0,0,w,h);
      gl.useProgram(pComposite);
      gl.activeTexture(gl.TEXTURE0);gl.bindTexture(gl.TEXTURE_2D,sceneTex);
      gl.uniform1i(uniform(pComposite,'uScene'),0);
      gl.activeTexture(gl.TEXTURE1);gl.bindTexture(gl.TEXTURE_2D,brightA.tex);
      gl.uniform1i(uniform(pComposite,'uBloom'),1);
      gl.uniform1f(uniform(pComposite,'uBloomIntensity'),params.bloomIntensity);
      gl.uniform1f(uniform(pComposite,'uVignette'),params.vignette);
      gl.uniform1f(uniform(pComposite,'uInkWash'),params.inkWash);
      gl.uniform1f(uniform(pComposite,'uWarmth'),params.warmth);
      gl.uniform1f(uniform(pComposite,'uSaturation'),params.saturation);
      gl.uniform1f(uniform(pComposite,'uTime'),timeSec%10);
      gl.drawArrays(gl.TRIANGLES,0,3);
    },
    dispose(){
      for(const r of [scene,brightA,brightB])if(r){gl.deleteFramebuffer(r.fbo);gl.deleteTexture(r.tex);}
      gl.deleteTexture(sceneTex);
      api.ok=false;
    },
    setPassthrough(on){passthrough=!!on;},
  };
  return api;
}

export { createPostFX, hardwarePostFX };
