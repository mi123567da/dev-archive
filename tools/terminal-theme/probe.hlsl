// Windows Terminal: normalize old Codex composer rows in a light PowerShell tab.
// No time dependency. Other rows and dark-mode tabs are passed through.
Texture2D tex0 : register(t0);
SamplerState s0 : register(s0);
cbuffer PixelShaderSettings : register(b0) {
    float Time;
    float Scale;
    float2 Resolution;
    float4 Background;
};
bool codexGray(float3 rgb) {
    return all(abs(rgb - 41.0 / 255.0) < 0.003);
}
float4 main(float4 pos : SV_POSITION, float2 uv : TEXCOORD) : SV_TARGET {
    float4 c = tex0.Sample(s0, uv);
    if (pos.x < 10) return float4(1,0,1,1);
    if (pos.x < 20) return float4(Background.rgb,1);
    if (pos.x < 30) return float4(Background.aaa,1);
    if (pos.x < 40) return float4(tex0.Load(int3(1,(int)pos.y,0)).rgb,1);
    if (pos.x < 50) return float4(tex0.Load(int3(1,(int)pos.y,0)).aaa,1);
    if (pos.x < 60) return float4(tex0.Load(int3(0,0,0)).rgb,1);
    return c;
}