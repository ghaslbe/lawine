let shaderSource = """
#include <metal_stdlib>
using namespace metal;
struct Uniforms {
  float4x4 viewProj, lightVP, invViewProj;
  float4 cam, sunDir, sunCol, ambSky, ambGround, skyTop, skyHor, params, camRight, camUp, theme;
  float4 lights[20];
};
// params: Zeit, Nacht, Nebeldichte, Polarlicht
struct TV { float4 p; float4 n; float4 c; float4 e; };
struct Inst { float4x4 m; float4 c; };
struct MV { packed_float3 p; packed_float3 n; };
struct Part { float4 ps; float4 c; };
struct VO { float4 pos [[position]]; float3 w; float3 n; float2 uv; float4 c; float4 sh; float ice; float cave; float lava; float water; };

// Biegt die gerade gerechnete Welt entlang der Streckenlinie (siehe Path.swift)
static float4 axis(float z, const device float4* B){ float f=clamp(-z+240.0,0.0,B[0].w-1.01); uint i=uint(f); return mix(B[i+1],B[i+2],f-float(i)); }
static float3 rot(float3 v, float t){ float c=cos(t),s=sin(t); return float3(v.x*c-v.z*s,v.y,v.x*s+v.z*c); }
static float3 bend(float3 p, const device float4* B, thread float& t){ float4 a=axis(p.z,B); t=a.z; return float3(a.x+cos(t)*p.x,p.y,a.y+sin(t)*p.x); }
// Aufrechte, kleine Dinge (Bäume, Pfosten, Leute) stehen starr, nur Langes biegt sich mit der Strecke
static float3 place(float4x4 m, float3 v, const device float4* B, thread float& t){ float3 p=(m*float4(v,1)).xyz, o=m[3].xyz;
  if(length(m[1].xz)<.5*length(m[1].xyz)&&max(length(m[0].xyz),length(m[2].xyz))<6.0) return bend(o,B,t)+rot(p-o,t);
  return bend(p,B,t); }
static float h21(float2 p){ p=fract(p*float2(123.34,456.21)); p+=dot(p,p+45.32); return fract(p.x*p.y); }
static float vn(float2 p){ float2 i=floor(p),f=fract(p); f=f*f*(3-2*f);
  return mix(mix(h21(i),h21(i+float2(1,0)),f.x),mix(h21(i+float2(0,1)),h21(i+float2(1,1)),f.x),f.y); }
static float fbm(float2 p){ float a=.5,s=0; for(int i=0;i<5;i++){ s+=a*vn(p); p=p*2.03+17.1; a*=.5;} return s; }

static float fbm3(float2 p){ return .5*vn(p)+.25*vn(p*2.03+17.1)+.125*vn(p*4.12+51.8)+.06; }
static float3 skyColor(float3 d, constant Uniforms& u, bool detail){
  float h=max(d.y,0.0);
  float3 c=mix(u.skyHor.rgb,u.skyTop.rgb,1-exp(-h*4.5));
  float s=max(dot(d,u.sunDir.xyz),0.0);
  c+=u.sunCol.rgb*(pow(s,8.0)*.10+pow(s,90.0)*.25)*(1-u.params.y*.8);
  if(detail){
    c+=u.sunCol.rgb*smoothstep(.9994,.9998,s)*mix(12.0,2.0,u.params.y);
    if(d.y>0.01){
      float2 q=d.xz/(d.y+.12);
      float cl=fbm(q*float2(.7,1.3)+u.params.x*.008);
      cl=smoothstep(.48,.82,cl)*smoothstep(0.01,.2,d.y);
      c=mix(c,mix(u.skyHor.rgb*1.05,u.sunCol.rgb*.5+u.ambSky.rgb*.5,.55),cl*.75*(1-u.params.y*.75));
      if(u.params.y>.5){
        float2 g=d.xz/(d.y+.4)*130; float st=h21(floor(g)); float2 f=fract(g)-.5;
        c+=step(.985,st)*smoothstep(.28,.0,length(f))*1.3;
      }
      if(u.params.w>0){
        float2 a=d.xz/(d.y+.25);
        for(int i=0;i<3;i++){
          float w=a.y*.6+float(i)*1.1+1.4*fbm(float2(a.x*.6+float(i)*3,u.params.x*.03));
          float band=exp(-pow(fract(w*.35)-.5,2)*70);
          float ray=.45+.55*vn(float2(a.x*9+float(i)*7,u.params.x*.25));
          c+=mix(float3(.05,.95,.5),float3(.5,.15,.9),smoothstep(.2,.75,d.y+.15*float(i)))*band*ray*smoothstep(.04,.25,d.y)*.42*u.params.w;
        }
      }
    }
  }
  return c;
}
static float3 fog(float3 c, float3 w, constant Uniforms& u, float k){
  float3 v=w-u.cam.xyz; float l=length(v); float f=1-exp(-pow(l*u.params.z*k,1.35));
  return mix(c,skyColor(normalize(float3(v.x,max(v.y,0.0)+l*.03,v.z)),u,false),f);
}
static float shadow(float4 sh, float3 n, depth2d<float> t, constant Uniforms& u){
  float2 uv=sh.xy*float2(.5,-.5)+.5;
  float edge=max(abs(sh.x),abs(sh.y)); if(edge>=1||sh.z>=1) return 1;
  constexpr sampler s(filter::linear,compare_func::less_equal,address::clamp_to_edge);
  float s0=0; float b=.0006+.0016*(1-saturate(dot(n,u.sunDir.xyz)));
  for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++) s0+=t.sample_compare(s,uv+float2(x,y)/2600.0,sh.z-b);
  return mix(s0/9,1.0,smoothstep(.85,1.0,edge));
}
static float3 lamps(float3 w, float3 n, constant Uniforms& u){
  float3 s=0; for(int i=0,m=int(u.theme.w+.5);i<m;i++){ if(u.lights[i].w<=0) continue; float3 d=u.lights[i].xyz-w; float r=dot(d,d);
    if(u.lights[i].w>=100){ s+=float3(.80,.92,1.15)*(u.lights[i].w-100)*(.15+.85*saturate(dot(n,normalize(d))))/(1+r*.004+r*r*.0000045); continue; }
    s+=float3(1.0,.62,.28)*u.lights[i].w*(.25+.75*saturate(dot(n,normalize(d))))/(1+r*.035); } return s; }

// Lava: dunkle Kruste treibt auf glühender Schmelze
static float3 lavaC(float2 p, float t){
  float a=fbm3(p*.8+float2(0,t*.22)); float b=fbm3(p*2.1+a*2.5+float2(t*.07,t*.35)); float k=a*.55+b*.45;
  float crust=smoothstep(.44,.58,k); float3 h=mix(float3(4.2,1.7,.28),float3(2.4,.42,.03),smoothstep(.28,.46,k));
  return mix(h,float3(.16,.022,.008),crust)*(.88+.12*sin(t*1.7+p.x)); }
vertex VO terrainV(uint i [[vertex_id]], const device TV* v [[buffer(0)]], constant Uniforms& u [[buffer(1)]], const device float4* B [[buffer(3)]]){
  VO o; float t; o.w=bend(v[i].p.xyz,B,t); o.pos=u.viewProj*float4(o.w,1); o.n=rot(v[i].n.xyz,t); o.uv=float2(v[i].p.w,v[i].n.w); o.c=v[i].c; o.ice=v[i].e.x; o.cave=v[i].e.y; o.lava=v[i].e.z; o.water=v[i].e.w; o.sh=u.lightVP*float4(o.w,1); return o; }
vertex float4 terrainS(uint i [[vertex_id]], const device TV* v [[buffer(0)]], constant Uniforms& u [[buffer(1)]], const device float4* B [[buffer(3)]]){ float t; return u.lightVP*float4(bend(v[i].p.xyz,B,t),1); }

fragment float4 terrainF(VO in [[stage_in]], constant Uniforms& u [[buffer(1)]], depth2d<float> sm [[texture(0)]]){
  float3 n=normalize(in.n); float3 V=u.cam.xyz-in.w; float dist=length(V); V/=dist;
  float t=in.uv.y; float2 xz=in.w.xz;
  if(in.water>.5){                            // Fluss und Wasserfall
    bool fall=in.water>1.5; float T=u.params.x; float2 q=fall?float2(in.w.z*1.1,in.w.y*.16+T*1.7):float2(in.w.z*.55,in.w.x*.16+in.uv.x*T*1.1);
    float a=fbm3(q*1.6), b=fbm3(q*float2(3.7,2.1)+float2(3,fall?T*1.1:in.uv.x*T*.8)); float edge=smoothstep(.62,1.0,abs(in.uv.y));
    int TH=int(u.theme.z+.5);
    float foam=fall?smoothstep(.34,.66,a*.55+b*.45+edge*.12):smoothstep(.56,.72,a*.5+b*.5+edge*.30);
    float3 nn=normalize(n+float3(a-.5,0,b-.5)*(fall?.5:.9)); float fr=.06+.7*pow(1-saturate(dot(nn,V)),4.0);
    float sh=shadow(in.sh,n,sm,u); float3 lit=u.sunCol.rgb*(.25+.75*saturate(dot(nn,u.sunDir.xyz)))*sh+u.ambSky.rgb*1.3+lamps(in.w,n,u);
    float3 c=mix(float3(.015,.17,.22),float3(.05,.40,.46),b)*lit; float3 R=reflect(-V,nn); R.y=abs(R.y); if(!fall) c=mix(c,skyColor(R,u,false),fr);
    if(TH==6){ c=mix(float3(.10,.035,.012),float3(.30,.13,.05),b)*lit; c+=u.sunCol.rgb*sh*pow(saturate(dot(nn,normalize(V+u.sunDir.xyz))),50.0)*.5; foam*=.6; }
    if(TH==3){ float ic=smoothstep(.60,.70,fbm3(in.w.xz*.23)+.25*vn(in.w.xz*1.7)-.08); c*=.55; foam=ic; }
    c=mix(c,(TH==6?float3(.52,.29,.15):float3(.88,.95,1))*lit,foam*(fall?.95:.8)); return float4(fog(c,in.w,u,1),1); }
  if(in.cave>1.5){                            // Eiswand: tiefes Blau, leuchtende Adern, Glanz
    float dp=in.cave-2; float2 q=float2(in.uv.x*.42,in.w.z*.30); float f=fbm(q), h=fbm(q*3.1+5);
    if(u.theme.x>.5){                         // Lavahöhle: Basalt mit glühenden Rissen, unten vom Strom beleuchtet
      float ddx=dfdx(f+h*.4), ddy=dfdy(f+h*.4); float3 a=dfdx(in.w), b=dfdy(in.w), r1=cross(b,n), r2=cross(n,a); float dt=dot(a,r1);
      n=normalize(abs(dt)*n-sign(dt)*(ddx*r1+ddy*r2)*1.8);
      float2 k=q*1.5+f*1.8; float v1=abs(vn(k)-.5), v2=abs(vn(k*2.4+3)-.5); float vein=(1-smoothstep(.0,.026,v1))*smoothstep(.42,.62,vn(q*.8+9))+.22*(1-smoothstep(.0,.02,v2));
      float pulse=.65+.35*sin(u.params.x*1.3+in.w.z*.13+f*6); float low=saturate(n.y*-.2+.5)*exp(-max(in.uv.x>8?16-in.uv.x-0.0:in.uv.x,0.0)*.0);
      float3 c=mix(float3(.045,.032,.032),float3(.17,.12,.11),smoothstep(.3,.75,f*.6+h*.4))*(float3(1.15,.42,.16)*(.55+.45*low)+lamps(in.w,n,u)*1.3);
      c+=mix(float3(2.0,.32,.03),float3(3.4,1.2,.15),vein)*vein*pulse*.62*(1-smoothstep(60.0,150.0,dist));
      float open=1-dp; c+=float3(.3,.2,.2)*(u.sunCol.rgb*.10+u.ambSky.rgb*.5)*open*open;
      return float4(fog(c,in.w,u,.35),1); }
    int TH=int(u.theme.z+.5);
    if(TH==3){                                // Schiffsrumpf: Planken mit Reif
      float pl=in.uv.x*.95, id=floor(pl), fr=fract(pl), L=in.w.z*.11+in.w.x*.11+h21(float2(id,3))*7; float tone=h21(float2(id,floor(L))); float grain=vn(float2(pl*9,(in.w.z+in.w.x)*.7));
      float gap=smoothstep(.0,.07,fr)*smoothstep(1.0,.93,fr)*smoothstep(.0,.02,fract(L)); float3 c=float3(.20,.115,.062)*(.55+.75*tone)*(.75+.5*grain)*mix(.18,1.0,gap); c=mix(c,float3(.62,.76,.88),smoothstep(.52,.75,f+n.y*-.12)*.7);
      c*=float3(.42,.50,.66)+lamps(in.w,n,u)*1.5; float open=1-dp; c+=float3(.45,.55,.7)*(u.sunCol.rgb*.10+u.ambSky.rgb*.5)*open*open*.6; return float4(fog(c,in.w,u,.35),1); }
    if(TH==2){                                // Stollen: dunkler Fels mit grünen und violetten Erzadern
      float x1=dfdx(f+h*.4), y1=dfdy(f+h*.4); float3 a=dfdx(in.w), b=dfdy(in.w), r1=cross(b,n), r2=cross(n,a); float dt=dot(a,r1); n=normalize(abs(dt)*n-sign(dt)*(x1*r1+y1*r2)*1.8);
      float2 k=q*1.3+f*1.6; float v=(1-smoothstep(.0,.024,abs(vn(k)-.5)))*smoothstep(.45,.62,vn(q*.7+9)); float3 g=mix(float3(.1,1.4,.7),float3(.9,.25,1.6),smoothstep(.4,.6,vn(q*.23+2)));
      float3 c=mix(float3(.06,.055,.06),float3(.20,.18,.17),smoothstep(.3,.75,f*.6+h*.4))*(float3(.45,.62,.62)+lamps(in.w,n,u)*1.5); c+=g*v*(.7+.3*sin(u.params.x*1.1+f*9))*(1-smoothstep(50.0,130.0,dist));
      float open=1-dp; c+=float3(.2,.26,.26)*(u.sunCol.rgb*.2+u.ambSky.rgb*.7)*open*open; return float4(fog(c,in.w,u,.35),1); }
    if(TH==6){                                // Zuckerhöhle: verdrehte Streifen
      float s=fract(in.uv.x*.055+(in.w.z+in.w.x)*.035+f*.25); float w=fwidth(s)+.01; float a=smoothstep(.0,w,s)*(1-smoothstep(.33,.33+w,s)), b=smoothstep(.5,.5+w,s)*(1-smoothstep(.72,.72+w,s));
      float3 c=mix(mix(float3(.98,.86,.90),float3(.95,.30,.52),a),float3(.45,.85,.72),b)*(.72+.35*h); float up=saturate(-n.y*.5+.5); c*=mix(.55,1.0,up); float3 R=reflect(-V,n); c+=.35*pow(1-saturate(dot(n,V)),3.0)+.5*pow(saturate(R.y*.4+h*.7),10.0);
      return float4(fog(c*.85,in.w,u,.35),1); }
    float ddx=dfdx(f+h*.35), ddy=dfdy(f+h*.35); float3 a=dfdx(in.w), b=dfdy(in.w), r1=cross(b,n), r2=cross(n,a); float dt=dot(a,r1);
    n=normalize(abs(dt)*n-sign(dt)*(ddx*r1+ddy*r2)*1.3);
    float2 k=q*1.9+f*2.2; float vein=(1-smoothstep(.0,.035,abs(vn(k)-.5)))+.5*(1-smoothstep(.0,.03,abs(vn(k*2.3+3)-.5)));
    float hue=vn(float2(in.w.z*.028,3)); float3 glow=mix(float3(.03,.42,.80),mix(float3(.02,.62,.66),float3(.26,.20,.90),smoothstep(.5,.8,hue)),smoothstep(.3,.6,hue));
    float up=saturate(-n.y*.5+.5);              // von oben scheint Licht durch die Decke
    float3 c=mix(float3(.006,.05,.15),glow*.55,smoothstep(.25,.8,f*.65+h*.35))*mix(.55,1.25,up);
    c+=glow*vein*.55*(1-smoothstep(40.0,110.0,dist));
    float fr=pow(1-saturate(dot(n,V)),3.0); c+=mix(glow,float3(.6,.85,1),.4)*fr*.55;
    float3 R=reflect(-V,n); c+=float3(.7,.92,1)*pow(saturate(R.y*.4+h*.75),9)*.9;
    c*=mix(1.0,.62,u.params.y);
    float open=1-dp; c+=mix(float3(.45,.68,.85),float3(.75),.3)*(u.sunCol.rgb*.10+u.ambSky.rgb*.55)*open*open;
    return float4(fog(c,in.w,u,.35),1); }
  float near=1-smoothstep(25.0,95.0,dist);
  // feine Unebenheiten und Pistenraupen-Rillen
  float e=.12; float a=fbm3(xz*1.7);
  float2 g=float2(fbm3((xz+float2(e,0))*1.7)-a,fbm3((xz+float2(0,e))*1.7)-a)/e;
  n=normalize(n-float3(g.x,0,g.y)*(t>0?.16:.07)*mix(.25,1.0,near));
  float groom=smoothstep(-.8,-2.5,t)*(1-u.theme.y);
  if(u.theme.y>.5){ float q=vn(xz*.13), q1=vn((xz+float2(.4,0))*.13), q2=vn((xz+float2(0,.4))*.13); n=normalize(n-float3(q1-q,0,q2-q)*1.3*mix(.3,1.0,near)); }
  if(u.theme.z>6.5) groom=.2*smoothstep(45.0,10.0,t);
  float ph=in.uv.x*24.0; float aa=1-smoothstep(.6,2.2,fwidth(ph));
  float patch=smoothstep(.38,.55,vn(xz*float2(.12,.03)));
  n=normalize(n+float3(cos(ph)*.17*groom*aa*patch,0,0));
  float tr=0; for(int i=0;i<3;i++){ float c=float(i)*4.1-4.2+3.2*sin(in.w.z*.037+float(i)*2.3)+1.2*sin(in.w.z*.11+float(i)); tr+=exp(-pow((in.uv.x-c)*7,2)); }
  float3 alb=mix(float3(.90,.93,.98),float3(.74,.70,.70),u.theme.x*smoothstep(.35,.7,vn(xz*.21)))*mix(.93,1.0,a);
  alb*=1-.16*saturate(tr)*groom*(1-smoothstep(50.0,130.0,dist));
  float ln0=u.theme.x; float rk=smoothstep(mix(.60,.93,ln0),mix(.50,.80,ln0),normalize(in.n).y+(fbm3(xz*.22)-.5)*.35)*smoothstep(mix(8.0,3.0,ln0),mix(16.0,9.0,ln0),t); float gg=saturate(-in.water); rk=max(rk,smoothstep(.0,.12,gg)*smoothstep(.93,.80,normalize(in.n).y));
  float3 rock=mix(float3(.13,.115,.11),float3(.30,.27,.25),fbm3(float2(xz.x+xz.y,in.w.y*2.5)*.5)); rock=mix(rock,rock*float3(.36,.30,.30),ln0);
  int TH=int(u.theme.z+.5); if(TH==6) rock=mix(float3(.17,.065,.03),float3(.36,.16,.075),fbm3(float2(xz.x+xz.y,in.w.y*2.5)*.5));
  alb=mix(alb,rock,rk); float melt=0;
  float pn=smoothstep(.25,.62,vn(float2(in.uv.x*1.1,in.w.z*.09))*.6+vn(float2(in.uv.x*5,in.w.z*.35))*.4); if(TH==5&&in.c.g>in.c.b*1.6&&in.c.g>in.c.r*1.6){ melt=smoothstep(.0,.16,in.c.g*1.12-vn(xz*.11)*.55-vn(xz*.5)*.3-vn(xz*2.6)*.14)*(1-rk); } else if(TH==7){                          // orange Balken vor der Kante, blaue Schwünge in der Wand
    float A=in.c.a, q=in.lava; float3 pc=in.c.rgb/max(A,.001); bool lip=pc.r>pc.b&&pc.g>.3; float br=vn(xz*1.3), fine=lip?vn(float2(in.uv.x*.5,q*5)):vn(float2(in.uv.x*6,(xz.x+xz.y)*.12));
    float f=lip?q/2.3:q*.62+.5*vn(xz*.05), on=lip?mix(.80,.30,saturate(q/17)):mix(.18,.80,saturate((q+9)/14)), w=fwidth(f)+.02, r=fract(f); float st=smoothstep(.0,w,r)*(1-smoothstep(on,on+w,r)); if(!lip){ float qw=fwidth(q)+.03; st=smoothstep(-1.4-qw,-1.4,q)*(1-smoothstep(.2,.2+qw,q)); }
    alb=mix(alb,pc*mix(.8,1.12,a),st*smoothstep(.22,.55,A+(br-.5)*.4)*(.62+.38*smoothstep(.2,.5,fine))*.9*(1-rk));
  } else alb=mix(alb,in.c.rgb/max(in.c.a,.001)*mix(.8,1.15,a),saturate(in.c.a)*pn*.85*(1-rk));
  if(melt>0){                                 // Frühlingswiese mit Halmen und Blumen
    float bl=vn(xz*float2(9,9))*.6+vn(xz*float2(27,23))*.4; float3 gr=mix(float3(.065,.16,.03),float3(.24,.40,.09),bl*.8+.35*(vn(xz*.09)-.4)); gr=mix(gr,float3(.24,.17,.09),smoothstep(.62,.8,vn(xz*.35+7))*.55);
    float2 fc=floor(xz*2.6), ff=fract(xz*2.6)-.5; float fh=h21(fc); if(fh>.90) gr=mix(gr,fh>.965?float3(1,.8,.12):fh>.93?float3(1,.45,.65):float3(1,.97,.95),smoothstep(.22,.12,length(ff+(h21(fc+3)-.5)*.4))*(1-smoothstep(18.0,50.0,dist)));
    alb=mix(alb,gr,melt); n=normalize(n+float3(bl-.5,0,vn(xz*21)-.5)*.35*melt*near); }
  if(TH==6){                                  // Zuckerguss mit Streuseln
    alb*=mix(float3(1),float3(1.0,.80,.88),smoothstep(.3,.75,vn(xz*.055))*(1-rk)); float2 k=xz*2.2+n.xz*.2, id=floor(k), q=fract(k)-.5; float hh=h21(id), an=hh*43; q=float2(q.x*cos(an)-q.y*sin(an),q.x*sin(an)+q.y*cos(an));
    float3 sc=hh>.97?float3(.95,.15,.35):hh>.94?float3(.15,.7,.55):hh>.91?float3(1,.65,.08):hh>.88?float3(.3,.45,.95):float3(.6,.25,.85); alb=mix(alb,sc,step(.85,hh)*smoothstep(.10,.06,abs(q.y))*smoothstep(.34,.28,abs(q.x))*(1-smoothstep(22.0,60.0,dist))*(1-rk)); }
  if(TH==2) alb*=mix(1.0,.62,smoothstep(.45,.75,vn(xz*.17)))*mix(1.0,.7,rk);
  // blankes Eis: blau, spiegelnd, mit Rissen und Luftblasen
  float ic=smoothstep(.34,.52,in.ice+(vn(xz*.9)-.5)*.30+(vn(xz*3.1)-.5)*.14)*step(.02,in.ice);
  if(ic>0){
    float3 gn=normalize(in.n); n=normalize(mix(n,gn-float3(g.x,0,g.y)*.018,ic));
    float2 q=xz*.55+fbm3(xz*.4)*1.6; float cr=1-smoothstep(.0,.030,abs(vn(q)-.5)); cr=max(cr,(1-smoothstep(.0,.035,abs(vn(q*2.3+7)-.5)))*.55);
    float dp=fbm3(xz*.33+V.xz*.5); float3 ib=mix(float3(.015,.20,.48),float3(.12,.55,.82),dp);
    ib=mix(ib,float3(.72,.90,1),cr*.55*(1-smoothstep(35.0,90.0,dist))); alb=mix(alb,ib,ic*.94);
  }
  float lw=max(fwidth(t),.02);
  float line=smoothstep(-1.0-lw,-1.0,t)*(1-smoothstep(-.6,-.6+lw,t))*(.65+.35*vn(xz*6));
  alb=mix(alb,in.uv.x>0?float3(.05,.2,.8):float3(.85,.08,.1),line*.85*(1-u.theme.y)*(TH==7?0.0:1.0)*step(gg,.02));
  float cv=saturate(in.cave); float sh=shadow(in.sh,n,sm,u)*(1-cv);
  float nl=dot(n,u.sunDir.xyz); float dif=saturate(mix(nl,nl*.8+.2,.35*(1-rk)));
  float3 amb=mix(u.ambGround.rgb,u.ambSky.rgb,n.y*.5+.5);
  amb=mix(amb,mix(float3(.03,.15,.27)*mix(1.0,.6,u.params.y),TH==2?float3(.07,.13,.12):TH==3?float3(.12,.11,.12):TH==5?float3(.30,.12,.10):TH==6?float3(.55,.34,.44):float3(.20,.075,.035),TH>1&&TH!=4?1.0:u.theme.x)*(.7+.6*vn(in.w.xz*.12)),cv); if(u.theme.x>.5) alb*=1-.55*cv;
  float3 c=alb*(u.sunCol.rgb*dif*sh+amb+lamps(in.w,n,u));
  float3 H=normalize(V+u.sunDir.xyz);
  c+=u.sunCol.rgb*sh*pow(saturate(dot(n,H)),40.0)*.12*(1-rk);
  if(ic>0){ float fr=.10+.75*pow(1-saturate(dot(n,V)),4.0); float3 R=reflect(-V,n); R.y=abs(R.y);
    c=mix(c,mix(skyColor(R,u,false),float3(.05,.38,.62),cv),fr*ic*.85); c+=u.sunCol.rgb*sh*ic*pow(saturate(dot(n,H)),220.0)*2.2; c+=float3(.0,.05,.10)*ic*(1-u.params.y*.6); }
  if(TH==5&&in.lava>.02){                     // Schmelzwasserbach
    float wt=smoothstep(.30,.52,in.lava+(vn(xz*1.9)-.5)*.3); float2 fl=xz*1.4+float2(u.params.x*1.3,u.params.x*.5); float ra=fbm3(fl), rb=fbm3(fl*2.3+4); float3 wn=normalize(float3(ra-.5,1.6,rb-.5)); float3 R=reflect(-V,wn); R.y=abs(R.y);
    float3 wc=mix(float3(.05,.17,.17),float3(.13,.32,.32),ra)*(amb*1.2+u.sunCol.rgb*sh*.6); wc=mix(wc,skyColor(R,u,false),.25+.6*pow(1-saturate(dot(wn,V)),4.0)); wc+=u.sunCol.rgb*sh*pow(saturate(dot(wn,H)),180.0)*2.5; wc=mix(wc,float3(.85,.93,.95)*(amb+u.sunCol.rgb*sh*.7),smoothstep(.60,.72,rb)*.7);
    c=mix(c*(1-.35*smoothstep(.05,.3,in.lava)),wc,wt); }
  if(ln0>.5&&t>0){                            // glühende Risse im Fels, Lavaströme mit warmem Saum
    float2 k=xz*.16+fbm3(xz*.09)*2.4; float v=(1-smoothstep(.0,.035,abs(vn(k)-.5)))*smoothstep(.45,.6,vn(xz*.035+4));
    c+=float3(2.2,.42,.04)*v*rk*(.6+.4*sin(u.params.x*.9+xz.x*.2))*smoothstep(10.0,18.0,t)*1.3;
    float lv=in.lava+(vn(xz*1.3)-.5)*.35*step(.02,in.lava); c*=1-.8*smoothstep(.12,.4,lv); c+=float3(1.1,.26,.03)*smoothstep(.02,.45,in.lava)*.35;
    c=mix(c,lavaC(xz*.55,u.params.x),smoothstep(.42,.55,lv)); }
  float2 sp=xz*38; float s=h21(floor(sp)); float tw=saturate(sin(s*400+dot(V,float3(90,70,80))));
  c+=u.sunCol.rgb*step(.992,s)*pow(tw,6)*smoothstep(.45,.1,length(fract(sp)-.5))*sh*(1-smoothstep(6.0,22.0,dist))*2.2*(1-rk)*(1-melt);
  return float4(fog(c,in.w,u,1),1);
}
// Bergkulisse
vertex VO mountV(uint i [[vertex_id]], const device TV* v [[buffer(0)]], constant Uniforms& u [[buffer(1)]]){
  VO o; o.w=v[i].p.xyz+float3(u.cam.x,u.cam.y,u.cam.z); o.pos=u.viewProj*float4(o.w,1); o.n=v[i].n.xyz; o.uv=v[i].p.xz; o.c=v[i].p.y; o.sh=0; o.lava=v[i].e.x; return o; }
fragment float4 mountF(VO in [[stage_in]], constant Uniforms& u [[buffer(1)]]){
  float2 p=in.uv*.012; float e=.35; float a=fbm(p);
  float2 g=float2(fbm(p+float2(e,0))-a,fbm(p+float2(0,e))-a)/e;
  float3 n=normalize(normalize(in.n)-float3(g.x,0,g.y)*2.6);
  float rk=smoothstep(.70,.52,n.y+(fbm(p*3)-.5)*.45);
  float3 alb=mix(float3(.90,.93,1)*(1-.45*u.theme.x),float3(.13,.14,.19)*(1-.6*u.theme.x),max(rk*.92,u.theme.x*.7));
  int TH=int(u.theme.z+.5); if(TH==6) alb=mix(float3(.98,.72,.84),float3(.34,.16,.10),rk*.85); if(TH==2||TH==4) alb*=.6; if(TH==5) alb=mix(alb,mix(float3(.10,.20,.07),float3(.55,.32,.38),smoothstep(.45,.65,vn(p*6))),smoothstep(190.0,-20.0,in.c.x+(fbm(p*2)-.5)*220)*.9);
  float forest=(TH==6||TH==5)?0.0:smoothstep(60.0,-120.0,in.c.x+(fbm(p*2)-.5)*260);
  alb=mix(alb,float3(.10,.14,.15),forest*step(.42,vn(p*14))*.8);
  float3 c=alb*(u.sunCol.rgb*saturate(dot(n,u.sunDir.xyz))+mix(u.ambGround.rgb,u.ambSky.rgb,n.y*.5+.5));
  float3 f=fog(c,in.w,u,mix(.17,.24,u.params.y));
  if(in.lava>.01) f+=lavaC(in.uv*.03,u.params.x)*smoothstep(.25,.8,in.lava)*1.1;
  return float4(mix(f,skyColor(normalize(float3(in.w.x-u.cam.x,40,in.w.z-u.cam.z)),u,false),smoothstep(-60.0,-330.0,in.c.x)),1);
}
vertex VO meshV(uint i [[vertex_id]], uint k [[instance_id]], const device MV* v [[buffer(0)]], constant Uniforms& u [[buffer(1)]], const device Inst* I [[buffer(2)]], const device float4* B [[buffer(3)]]){
  VO o; float4x4 m=I[k].m; float bt; float4 w=float4(place(m,float3(v[i].p),B,bt),1);
  float3 s=float3(length_squared(m[0].xyz),length_squared(m[1].xyz),length_squared(m[2].xyz));
  float ca=I[k].c.a, fr=fract(ca), T=u.params.x; o.ice=h21(m[3].xz);
  if(fr>.03){ float near=smoothstep(75.0,18.0,length(w.xyz-u.cam.xyz)); w.y+=pow(abs(sin(T*(4.2+fr*5)+fr*40)),1.6)*(.05+.30*near); w.x+=sin(T*3.1+fr*60)*.05; }      // Publikum hüpft
  if(ca>8.5&&ca<9.5){ float py=max(float(v[i].p[1]),0.0), st=u.theme.z>3.5&&u.theme.z<4.5?3.2:1.0; float g=sin(T*1.1+m[3].x*.06+m[3].z*.05)*.6+.4*sin(T*2.7+m[3].x*.4)+st-1; w.xz+=float2(.8,.35)*g*py*py*.02*st*length(m[1].xyz);
    w.y+=sin(T*3.3+float(v[i].p[0])*9+m[3].z)*.012*length(m[0].xyz)*st*length(float2(v[i].p[0],v[i].p[2])); }      // Wind
  o.w=w.xyz; o.pos=u.viewProj*w; o.n=rot(float3x3(m[0].xyz,m[1].xyz,m[2].xyz)*(float3(v[i].n)/s),bt);
  o.uv=float2(length(float3(v[i].n)),v[i].p[1]); o.cave=v[i].p[ca>11.5?2:0]; o.c=I[k].c; o.sh=u.lightVP*w; return o; }
vertex float4 meshS(uint i [[vertex_id]], uint k [[instance_id]], const device MV* v [[buffer(0)]], constant Uniforms& u [[buffer(1)]], const device Inst* I [[buffer(2)]], const device float4* B [[buffer(3)]]){
  float t; return u.lightVP*float4(place(I[k].m,float3(v[i].p),B,t),1); }
fragment float4 meshF(VO in [[stage_in]], constant Uniforms& u [[buffer(1)]], depth2d<float> sm [[texture(0)]]){
  float3 n=normalize(in.n), V=normalize(u.cam.xyz-in.w); float m=in.c.a; float3 alb=in.c.rgb;
  if(m>11.5){                                 // Pfeilwand: Leuchtpfeile laufen in Fahrtrichtung
    float s=-in.cave*2-u.params.x*1.5, Y=in.uv.y, d=fract(s+abs(Y)*1.1), wv=.55+.45*sin((s+u.params.x*.4)*1.57); float p=smoothstep(.0,.06,d)*smoothstep(.46,.40,d)*step(abs(Y),.40);
    float3 c=mix(float3(.012,.03,.08),alb*(.45+.75*wv),p); return float4(fog(c*mix(1.0,2.0,u.params.y),in.w,u,1),1); }
  if(m>10.5){                                 // Bildschirm: laufende Pfeile, Balken, Wellen
    float T=u.params.x+in.ice*20, X=in.cave, Y=in.uv.y; int k=int(fmod(floor(T/3.0),3.0)); float p=0; float3 c2=alb.bgr;
    if(k==0) p=step(.5,fract((Y+abs(X)*.7)*4-T*1.6)); else if(k==1){ float b=floor((X+.5)*9); p=step(Y+.5,.15+.75*abs(sin(T*2.3+b*1.7))*abs(cos(T*1.1+b))); } else p=smoothstep(.08,.0,abs(Y-.3*sin(X*9+T*3)*cos(T)))+step(.8,fract(Y*3+T*.4))*.5;
    float px=.75+.25*step(.12,fract(X*42))*step(.12,fract(Y*56)); return float4(fog(mix(c2*.10,alb,saturate(p))*px*mix(.8,1.9,u.params.y),in.w,u,1),1); }
  if(m>9.5){ float b=.22+.78*smoothstep(-.2,.5,sin(u.params.x*2.6+in.ice*50)); return float4(fog(alb*b*mix(1.1,3.2,u.params.y),in.w,u,1),1); }      // blinkende Lichterkette
  if(m>8.5){                                  // Nadeln und Laub: innen dunkel, Schnee oben, Sonne scheint durch
    float cd=length(u.cam.xyz-in.w); if(cd<7&&h21(floor(in.pos.xy))>smoothstep(2.5,7.0,cd)) discard_fragment();
    int TH=int(u.theme.z+.5); float ao=saturate(in.uv.x); float nz=vn(in.w.xz*3.1+in.w.y*2.3), ny=vn(float2(in.w.x+in.w.z,in.w.y)*7.0);
    alb*=(.30+.95*ao*ao)*(.80+.4*ny); float s=TH==5?0.0:smoothstep(.46,.74,n.y*.50+nz*.55+ao*.10-.08)*smoothstep(.45,.85,ao); alb=mix(alb,float3(.90,.94,1),s*.92);
    float sh=shadow(in.sh,n,sm,u), nl=dot(n,u.sunDir.xyz); float back=pow(saturate(dot(-V,u.sunDir.xyz)),3.0)*(1-s);
    float3 amb=mix(u.ambGround.rgb,u.ambSky.rgb,n.y*.5+.5)*(.45+.6*ao); float3 c=alb*(u.sunCol.rgb*(saturate(nl*.75+.25)*sh+back*sh*1.6*ao)+amb+lamps(in.w,n,u));
    c+=(u.ambSky.rgb*.4+u.sunCol.rgb*.2*sh)*pow(1-saturate(dot(n,V)),4.0)*.35*ao; return float4(fog(c,in.w,u,1),1); }
  if(m>7.5){                                  // Gelee: durchscheinend, satte Farbe, Glanzlicht
    float sh=shadow(in.sh,n,sm,u), nv=saturate(dot(n,V)); float3 L=u.sunDir.xyz, H=normalize(V+L); float3 R=reflect(-V,n); R.y=abs(R.y);
    float3 c=alb*(u.sunCol.rgb*(.35+.5*saturate(dot(n,L)*.6+.4)*sh)+u.ambSky.rgb*1.1+lamps(in.w,n,u)); c+=alb*alb*u.sunCol.rgb*pow(saturate(dot(-V,L)*.5+.5),2.0)*.5*(1-nv);
    c=mix(c,skyColor(R,u,false),.05+.35*pow(1-nv,4.0)); c+=u.sunCol.rgb*sh*pow(saturate(dot(n,H)),120.0)*2.0; return float4(fog(c,in.w,u,1),1); }
  if(m>6.5) return float4(fog(lavaC(float2(in.w.x+in.w.z,in.w.y*.55+u.params.x*.9)*.8,u.params.x),in.w,u,.6),1);
  if(m>2.5&&m<3.5) return float4(fog(alb*mix(1.0,3.2,u.params.y),in.w,u,1),1);
  float cd=length(u.cam.xyz-in.w); if(m>1.5&&m<2.5&&cd<7&&h21(floor(in.pos.xy))>smoothstep(2.5,7.0,cd)) discard_fragment();
  if(m>1.5&&m<2.5){ float s=smoothstep(.12,.55,n.y+(vn(in.w.xz*2.3+in.w.y)-.5)*.55); alb=mix(alb,float3(.9,.94,1),s); }
  if(m>4.5&&m<5.5){                           // Fels: Schichten, Risse, Schnee auf Absätzen
    float2 q=float2(in.w.x+in.w.z*.8,in.w.y*1.6+in.w.x*.25); float f=fbm(q*.45), g=fbm(q*1.7+9);
    float dx=dfdx(f+g*.5), dy=dfdy(f+g*.5); float3 a=dfdx(in.w), b=dfdy(in.w), r1=cross(b,n), r2=cross(n,a); float dt=dot(a,r1);
    n=normalize(abs(dt)*n-sign(dt)*(dx*r1+dy*r2)*1.5);
    alb=mix(alb*.42,alb*1.35,smoothstep(.25,.75,f*.6+g*.4)); alb*=1-.45*smoothstep(.06,.0,abs(g-.5));
    alb=mix(alb,float3(.9,.94,1),smoothstep(.50,.72,n.y+(f-.5)*.5)); m=1; }
  if(m>5.5) m=1;
  float sh=shadow(in.sh,n,sm,u); float nl=dot(n,u.sunDir.xyz);
  float3 amb=mix(u.ambGround.rgb,u.ambSky.rgb,n.y*.5+.5);
  float3 c=alb*(u.sunCol.rgb*saturate(nl*.85+.15)*sh+amb+lamps(in.w,n,u));
  float fr=pow(1-saturate(dot(n,V)),4.0); float3 H=normalize(V+u.sunDir.xyz);
  if(m>3.5){ c=mix(c,skyColor(reflect(-V,n)*float3(1,sign(reflect(-V,n).y),1),u,false),.25+.5*fr)+float3(.05,.28,.38)*.55; c+=u.sunCol.rgb*sh*pow(saturate(dot(n,H)),80.0)*1.5; }
  else c+=(u.ambSky.rgb*.5+u.sunCol.rgb*.25*sh)*fr*.6+u.sunCol.rgb*sh*pow(saturate(dot(n,H)),30.0)*.12;
  return float4(fog(c,in.w,u,1),1);
}
struct FV { float4 p,n,c,c2; };
struct FO { float4 pos [[position]]; float3 w; float3 n; float2 uv; float4 c; float4 c2; float4 sh; float mat [[flat]]; };
vertex FO figV(uint i [[vertex_id]], const device FV* v [[buffer(0)]], constant Uniforms& u [[buffer(1)]], const device float4* B [[buffer(3)]]){
  FO o; o.w=v[i].p.xyz; o.pos=u.viewProj*float4(o.w,1); o.n=v[i].n.xyz; o.uv=float2(v[i].p.w,v[i].n.w); o.c=v[i].c; o.c2=v[i].c2; o.sh=u.lightVP*float4(o.w,1); o.mat=v[i].c.w; return o; }
vertex float4 figS(uint i [[vertex_id]], const device FV* v [[buffer(0)]], constant Uniforms& u [[buffer(1)]], const device float4* B [[buffer(3)]]){ return u.lightVP*float4(v[i].p.xyz,1); }
// Relief aus einer Höhenfunktion über Bildschirm-Ableitungen
static float3 bump(float3 n, float3 w, float h){
  float3 a=dfdx(w), b=dfdy(w), r1=cross(b,n), r2=cross(n,a); float det=dot(a,r1);
  return normalize(abs(det)*n-sign(det)*(dfdx(h)*r1+dfdy(h)*r2)); }
static float ln(float d, float w){ float f=fwidth(d)+1e-5; return 1-smoothstep(w-f*.5,w+f,abs(d)); }
static float gt(float d){ float f=fwidth(d)+1e-5; return smoothstep(-f,f,d); }
// Motive in lokalen Koordinaten von -1 bis 1, wie Emblem in Figure.swift.
static float riderMark(float2 p, int emblem) {
  float x=p.x, y=p.y;
  if(emblem==0) {
    float ridge=max(.73-1.85*abs(x+.19),.38-1.7*abs(x-.39));
    return gt(ridge-y)*gt(y+.59)*(1-.75*gt(ridge-y-.35)*gt(y+.34));
  }
  if(emblem==1) {
    float upper=min(.84-y,min(y+.12,.29-abs(x-.56*y+.19)));
    float lower=min(y+.84,min(.12-y,.29-abs(x-.56*y-.19)));
    return gt(max(upper,lower));
  }
  if(emblem==2) {
    float2 q=abs(p);
    float crossArm=max(q.x,q.y)+3.6*min(q.x,q.y);
    float diagonal=max(q.x,q.y)+2.4*abs(q.x-q.y);
    return gt(max(.9-crossArm,.56-diagonal));
  }
  float tree=max(min(.83-y-1.85*abs(x),y-.12),min(.48-y-1.6*abs(x),y+.22));
  tree=max(tree,min(.15-y-1.36*abs(x),y+.56));
  return gt(max(tree,min(.10-abs(x),.31-abs(y+.48))));
}
fragment float4 figF(FO in [[stage_in]], constant Uniforms& u [[buffer(1)]], depth2d<float> sm [[texture(0)]]){
  float3 V=normalize(u.cam.xyz-in.w), n=normalize(in.n); if(dot(n,V)<-.15) n=-n;
  int code=int(in.mat+.5), m=code & 15, emblem=code >> 4; float3 c=in.c.rgb, c2=in.c2.rgb; float U=in.uv.x, v=in.uv.y;
  float gloss=20, spec=.10, sheen=.6, wrap=.2; float h=0; float dist=length(u.cam.xyz-in.w);
  float fu=min(U,1-U), nr=1-smoothstep(5.0,13.0,dist);
  float3 dark=float3(.022,.024,.03);
  if(m==5){                                   // Jacke
    float d=abs(cos(U*6.2832)), yoke=v-(.80-.20*d);
    float a=gt(yoke), b=gt(yoke+.030)*(1-a);
    c=mix(c,c2,a); c=mix(c,dark,b);
    c=mix(c,dark,ln(v-.022,.022));
    float2 patch=float2((U-.5)*8.6,(v-.355)*5.2);
    float radius=length(patch);
    c=mix(c,dark,gt(1.02-radius)*.88);
    c=mix(c,c2,max(ln(radius-.93,.036),riderMark(patch,emblem)));
    // Kontrastnähte an der Schulter und am Bund.
    c=mix(c,c2,.8*ln(yoke+.049,.006)*nr);
    c=mix(c,dark,.65*ln(v-.072,.006)*nr);
    float zip=ln(fu,.0075)*(1-gt(v-.96)); c=mix(c,dark,zip); c=mix(c,float3(.6),ln(fu,.0018)*step(.5,fract(v*70))*nr);
    float pk=ln(fu-.115-(v-.27)*.25,.004)*step(.19,v)*step(v,.34); c=mix(c,dark,pk);
    h=(vn(float2(U*26,v*22))*.004+vn(float2(U*60,v*50))*.0015)*nr; spec=.30; gloss=26;
  } else if(m==6){                            // Ärmel
    float a=gt(v-.20)*(1-gt(v-.33)), b=ln(v-.355,.012); c=mix(c,c2,a); c=mix(c,dark,b); c=mix(c,dark,gt(v-.945));
    float cuff=ln(v-.86,.016)+ln(v-.905,.008);
    c=mix(c,c2,saturate(cuff));
    c=mix(c,dark,.35*gt(v-.42)*gt(.62-v)*gt(.22-fu));
    h=(vn(float2(U*14,v*24))*.0035+vn(float2(U*30,v*60))*.0012)*nr; spec=.30; gloss=26;
  } else if(m==7){                            // Hose
    c=mix(c,c2,ln(fu,.022)); c=mix(c,dark,ln(fu-.032,.004)*.8);
    float2 q=float2(fu-.10,v-.30); float box=max(abs(q.x)/.055,abs(q.y)/.085); c*=1-.45*ln(box-1,.06); c*=1-.4*ln(q.y-.045,.004)*step(box,1.0);
    c*=.92+.16*vn(float2(U*40,v*60)); h=(vn(float2(U*12,v*18))*.005+vn(float2(U*44,v*60))*.001)*nr; spec=.10;
  } else if(m==8){                            // Strick
    float st=step(.36,fract(v*3.2+.22)); c=mix(c2,c,st);
    float2 k=float2(U*44,v*26); k.y+=abs(fract(k.x)-.5)*.9; float kn=(1-abs(fract(k.x)*2-1))*.6+(1-abs(fract(k.y)*2-1))*.4;
    float vis=1-smoothstep(.35,1.0,max(fwidth(U*44),fwidth(v*26))); c*=mix(.86,.62+.5*kn,vis); h=kn*.0035*vis; spec=.02; sheen=1.1; wrap=.35;
  } else if(m==15){                           // Wangen unter der Skibrille
    float2 cheek=float2((abs(U-.5)-.108)*18,(v-.36)*13);
    c=mix(c,c*float3(1.14,.63,.64),.65*exp(-dot(cheek,cheek)));
    spec=.1; gloss=18; wrap=.4; sheen=.35;
  } else if(m==9){ spec=.10; gloss=18; wrap=.4; c+=float3(.05,.0,.0)*(1-abs(dot(n,V))); sheen=.35; }
  else if(m==10){ spec=.55; gloss=60; sheen=.5; }
  else if(m==12){                             // Board-Design
    float z=v*2-1, x=U*2-1; float p=fract(abs(z)*2.6-abs(x)*.32); float3 b2=c*.25;
    c=mix(c,b2,gt(abs(z)-.36)*(1-gt(abs(z)-.80))); c=mix(c,c2,gt(p-.70)*gt(abs(z)-.30)); 
    c=mix(c,c2,ln(abs(x)-.86,.03)); c=mix(c,c2*.9,ln(x-z*2.2,.12)*step(abs(z),.22)); spec=.8; gloss=90; sheen=.6;
    float2 tip=float2(x*1.25,(abs(z)-.685)*6.8);
    c=mix(c,dark,gt(1-length(tip))*.9);
    c=mix(c,c2,riderMark(tip,emblem));
    c=mix(c,float3(.85,.9,.97),smoothstep(.62,.78,fbm(in.uv*float2(5,17)))*.55); }
  else if(m==13){ float s=vn(float2(U*70,v*7)); c*=.65+.6*s; h=s*.002*nr; spec=.12; gloss=14; sheen=.9; wrap=.35; }
  else if(m==14){
    float2 badge=float2((U-.5)*2.3,(v-.5)*12);
    c=mix(c,c2,gt(sin(v*24+U*5)-.2));
    c=mix(c,dark,gt(1-length(badge)));
    c=mix(c,c2,riderMark(badge,emblem));
    spec=.7; gloss=90;
  }
  else { c*=.92+.16*vn(in.w.xy*0+float2(U*30,v*30)); h=vn(float2(U*22,v*18))*.0015*nr; }
  if(h!=0) n=bump(n,in.w,h);
  float sh=shadow(in.sh,n,sm,u), ao=in.c2.a, nl=dot(n,u.sunDir.xyz);
  float3 bounce=u.sunCol.rgb*.16*saturate(-n.y*.6+.4)*saturate(u.sunDir.y*1.6);   // Licht vom Schnee
  float3 amb=(mix(u.ambGround.rgb,u.ambSky.rgb,n.y*.5+.5)+bounce)*ao;
  float3 o=c*(u.sunCol.rgb*saturate((nl+wrap)/(1+wrap))*sh*mix(1.0,ao,.5)+amb+lamps(in.w,n,u));
  float nv=saturate(dot(n,V)), fr=pow(1-nv,4.0); float3 H=normalize(V+u.sunDir.xyz); float sp=pow(saturate(dot(n,H)),gloss);
  if(m==11){ float3 R=reflect(-V,n); float3 env=R.y>0?skyColor(R,u,false):u.ambSky.rgb*1.3+u.sunCol.rgb*.35;
    float3 tint=mix(c,c.gbr,saturate(in.uv.y*.9+fr*.5)*.45); o=tint*.10*(amb+u.sunCol.rgb*sh)+env*tint*(.75+.6*fr)+u.sunCol.rgb*sh*pow(saturate(dot(n,H)),160.0)*3; }
  else o+=u.sunCol.rgb*sh*sp*spec+(u.ambSky.rgb*.55+u.sunCol.rgb*.22*sh)*fr*sheen*.6*ao;
  return float4(fog(o,in.w,u,1),1);
}
struct SO { float4 pos [[position]]; float2 uv; };
vertex SO fullV(uint i [[vertex_id]]){ SO o; float2 p=float2((i<<1)&2,i&2); o.pos=float4(p*2-1,1,1); o.uv=float2(p.x,1-p.y); return o; }
fragment float4 skyF(SO in [[stage_in]], constant Uniforms& u [[buffer(1)]]){
  float4 a=u.invViewProj*float4(in.uv.x*2-1,1-in.uv.y*2,1,1); return float4(skyColor(normalize(a.xyz/a.w-u.cam.xyz),u,true),1); }

vertex VO partV(uint i [[vertex_id]], uint k [[instance_id]], const device Part* P [[buffer(0)]], constant Uniforms& u [[buffer(1)]], const device float4* B [[buffer(3)]]){
  VO o; float t; float2 q=float2(i&1,i>>1)*2-1; float3 w=(P[k].ps.w>100?u.cam.xyz+P[k].ps.xyz:bend(P[k].ps.xyz,B,t))+(u.camRight.xyz*q.x+u.camUp.xyz*q.y)*P[k].ps.w;
  o.w=w; o.pos=u.viewProj*float4(w,1); o.uv=q; o.c=P[k].c; o.n=UP3; o.sh=0; return o; }
fragment float4 partF(VO in [[stage_in]], constant Uniforms& u [[buffer(1)]]){
  float a=saturate(1-length(in.uv)); a*=a*(3-2*a); float al=abs(in.c.a);
  float3 c=in.c.a<0?in.c.rgb*4:in.c.rgb*(u.sunCol.rgb*.55+u.ambSky.rgb+lamps(in.w,float3(0,1,0),u));
  return float4(c,1)*a*al; }
vertex VO trailV(uint i [[vertex_id]], const device Part* P [[buffer(0)]], constant Uniforms& u [[buffer(1)]], const device float4* B [[buffer(3)]]){
  VO o; float t; o.w=bend(P[i].ps.xyz,B,t); o.pos=u.viewProj*float4(o.w,1); o.pos.z-=.0002*o.pos.w; o.uv=float2(P[i].ps.w,0); o.c=P[i].c; if(o.c.a>1.001) o.c.rgb=rot(o.c.rgb*2-1,t)*.5+.5; o.n=UP3; o.sh=0; return o; }
fragment float4 trailF(VO in [[stage_in]], constant Uniforms& u [[buffer(1)]]){
  if(in.c.a>1.001){                           // Rinne im Tiefschnee: beleuchtete und beschattete Flanke
    float U=in.uv.x, k=(in.c.a-1)*(1-smoothstep(.88,1.0,abs(U))); float3 sd=normalize(in.c.rgb*2-1); float w=(vn(in.w.xz*5)-.5)*.16; U+=w;
    float q=abs(U)-.68; float s=7.0*U*exp(-4.2*U*U)-sign(U)*13.0*q*exp(-26*q*q); float3 n=normalize(float3(0,1,0)-sd*s*.42);
    float dl=(dot(n,u.sunDir.xyz)-u.sunDir.y); float dark=saturate(max(-dl,0.0)*1.15+.30*exp(-5*U*U))*k*.78;
    return float4(u.sunCol.rgb*max(dl,0.0)*.45*k+u.ambSky.rgb*dark*.55,dark); }
  if(in.c.a<-1.9){ float g=(-in.c.a-2)*pow(saturate(1-abs(in.uv.x)),1.2); return float4(in.c.rgb*2.3,.9)*g; }      // Feuerwerk: satte Farbe ohne weißen Kern
  if(in.c.a<0){ float g=-in.c.a*pow(saturate(1-abs(in.uv.x)),1.5); return float4(in.c.rgb*3.2+pow(saturate(1-abs(in.uv.x)*1.6),3)*2.5,.6)*g; }
  float a=in.c.a*(1-smoothstep(.55,1.0,abs(in.uv.x))); return float4(u.ambSky.rgb*in.c.rgb,1)*a; }

fragment float4 brightF(SO in [[stage_in]], texture2d<float> t [[texture(0)]]){
  constexpr sampler s(filter::linear); float3 c=min(t.sample(s,in.uv).rgb,float3(12)); float l=max(c.r,max(c.g,c.b));
  return float4(c*smoothstep(.95,2.2,l),1); }
struct Post { float4 a, b; };  // Tempo-Unschärfe, Bildformat, Abdunklung, HUD
static float3 aces(float3 x){ return saturate((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14)); }
fragment float4 postF(SO in [[stage_in]], constant Post& p [[buffer(0)]], texture2d<float> t [[texture(0)]], texture2d<float> b [[texture(1)]], texture2d<float> hud [[texture(2)]]){
  constexpr sampler s(filter::linear,address::clamp_to_edge);
  float2 d=in.uv-float2(.5,.52); float r=length(d*float2(p.a.y,1)); float k=p.a.x*smoothstep(.22,.95,r)*.09;
  float3 c=0; float j=h21(in.pos.xy); for(int i=0;i<8;i++) c+=t.sample(s,in.uv-d*k*(float(i)+j)/8).rgb; c/=8;
  c+=b.sample(s,in.uv).rgb*.55;
  if(p.b.z>.01){                              // Sonne in der Linse
    float2 su=p.b.xy, ar=float2(p.a.y,1); float v=0; for(int i=0;i<5;i++){ float2 o=float2(i==1?.006:i==2?-.006:0,i==3?.01:i==4?-.01:0); float2 q=su+o; if(all(q>0)&&all(q<1)) v+=smoothstep(3.0,8.0,t.sample(s,q).r)*.2; }
    v*=p.b.z; if(v>.01){ float2 e=(in.uv-su)*ar; float an=atan2(e.y,e.x), l=length(e); c+=float3(1,.72,.42)*v*(.10/(1+l*l*60)+.05*pow(abs(cos(an*3)),40.0)*exp(-l*4)+.03*exp(-l*3));
      float2 ax=.5-su; for(int i=1;i<5;i++){ float2 g=(in.uv-(su+ax*(.55*float(i)+.25)))*ar; float rr=.018+.022*float(i%3), d2=length(g); float3 gc=i==1?float3(.3,.7,1):i==2?float3(1,.5,.2):i==3?float3(.4,1,.5):float3(.7,.4,1); c+=gc*v*.045*smoothstep(rr,rr*.7,d2)*(.4+.6*smoothstep(rr*.4,rr,d2)); } } }
  c=aces(c*.82); float l=dot(c,float3(.3,.59,.11)); c=mix(float3(l),c,1.14);
  c*=1-.32*smoothstep(.45,1.15,r); c*=1-p.a.z;
  if(p.a.w>0){ float4 h=hud.sample(s,in.uv); c=c*(1-h.a)+h.rgb; }
  return float4(c,1);
}
""".replacingOccurrences(of: "UP3", with: "float3(0,1,0)")
