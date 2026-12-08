// 生成 1024x1024 图标：紫色渐变 + 三个堆叠账号 + 电量指示
import { deflateSync } from 'node:zlib';
import { writeFileSync, mkdirSync } from 'node:fs';
import { dirname } from 'node:path';

const S = 1024;
const px = new Uint8Array(S * S * 4);

const T = (() => { const t = new Uint32Array(256); for (let n=0;n<256;n++){let c=n;for(let k=0;k<8;k++)c=c&1?0xedb88320^(c>>>1):c>>>1;t[n]=c>>>0;} return t; })();
const crc = b => { let c=0xffffffff; for(let i=0;i<b.length;i++)c=T[(c^b[i])&0xff]^(c>>>8); return (c^0xffffffff)>>>0; };
const chunk = (type,data) => { const l=Buffer.alloc(4); l.writeUInt32BE(data.length,0); const body=Buffer.concat([Buffer.from(type,'ascii'),data]); const c=Buffer.alloc(4); c.writeUInt32BE(crc(body),0); return Buffer.concat([l,body,c]); };
const lerp=(a,b,t)=>a+(b-a)*t;
const blend=(x,y,r,g,b,a)=>{const i=(y*S+x)*4,sa=a/255,da=px[i+3]/255,oa=sa+da*(1-sa);if(oa<=0)return;px[i]=Math.round((r*sa+px[i]*da*(1-sa))/oa);px[i+1]=Math.round((g*sa+px[i+1]*da*(1-sa))/oa);px[i+2]=Math.round((b*sa+px[i+2]*da*(1-sa))/oa);px[i+3]=Math.round(oa*255);};

// 底：深紫渐变
for (let y=0;y<S;y++) for (let x=0;x<S;x++){
  const t=Math.min(1,(x/S)*0.4+(y/S)*0.8), e=t*t*(3-2*t);
  blend(x,y,Math.round(lerp(124,38,e)),Math.round(lerp(88,20,e)),Math.round(lerp(232,72,e)),255);
}
// 右上加光
for (let y=0;y<S;y++) for (let x=0;x<S;x++){
  const dx=(x-S*0.8)/(S*0.45), dy=(y-S*0.18)/(S*0.45), d=Math.sqrt(dx*dx+dy*dy);
  if(d<1) blend(x,y,190,160,255,Math.round(46*(1-d)*(1-d)));
}
const rr=(x0,y0,w,h,rad,col,alpha=255)=>{
  for(let y=Math.floor(y0);y<Math.ceil(y0+h);y++)for(let x=Math.floor(x0);x<Math.ceil(x0+w);x++){
    if(x<0||y<0||x>=S||y>=S)continue;
    const cx=Math.min(Math.max(x+0.5,x0+rad),x0+w-rad), cy=Math.min(Math.max(y+0.5,y0+rad),y0+h-rad);
    const edge=rad-Math.hypot(x+0.5-cx,y+0.5-cy);
    if(edge>=0)blend(x,y,col[0],col[1],col[2],alpha);
    else if(edge>-1.2)blend(x,y,col[0],col[1],col[2],Math.round(alpha*(edge+1.2)/1.2));
  }
};
const circ=(cx,cy,r,col,alpha=255)=>{
  for(let y=Math.floor(cy-r);y<Math.ceil(cy+r);y++)for(let x=Math.floor(cx-r);x<Math.ceil(cx+r);x++){
    const d=Math.hypot(x-cx,y-cy);
    if(d<=r)blend(x,y,col[0],col[1],col[2],alpha);
    else if(d<r+1.2)blend(x,y,col[0],col[1],col[2],Math.round(alpha*(r+1.2-d)/1.2));
  }
};

const W=[255,255,255];
// 三张账号卡片，层层后移
const cw=S*0.52, ch=S*0.22, cxp=(S-cw)/2, rad=ch*0.28, gap=ch*0.30;
const baseY=S*0.24;
rr(cxp+S*0.075, baseY+(ch+gap)*2, cw*0.85, ch, rad, W, 70);
rr(cxp+S*0.038, baseY+(ch+gap)*1, cw*0.925, ch, rad, W, 120);
rr(cxp, baseY, cw, ch, rad, W, 255);
// 卡片里的头像圆 + 名字条
circ(cxp+ch*0.55, baseY+ch/2, ch*0.20, [124,88,232], 235);
rr(cxp+ch*1.05, baseY+ch*0.30, cw*0.42, ch*0.14, ch*0.07, [124,88,232], 210);
rr(cxp+ch*1.05, baseY+ch*0.56, cw*0.28, ch*0.10, ch*0.05, [124,88,232], 130);
// 电量条
const by=baseY+(ch+gap)*3+S*0.03;
rr(S*0.28, by, S*0.44, S*0.045, S*0.0225, W, 210);
rr(S*0.28, by, S*0.30, S*0.045, S*0.0225, [255,196,60], 255);

const raw=Buffer.alloc((S*4+1)*S);
for(let y=0;y<S;y++){raw[y*(S*4+1)]=0;for(let x=0;x<S*4;x++)raw[y*(S*4+1)+1+x]=px[y*S*4+x];}
const ihdr=Buffer.alloc(13); ihdr.writeUInt32BE(S,0); ihdr.writeUInt32BE(S,4); ihdr[8]=8; ihdr[9]=6;
const png=Buffer.concat([Buffer.from([0x89,0x50,0x4e,0x47,0x0d,0x0a,0x1a,0x0a]),chunk('IHDR',ihdr),chunk('IDAT',deflateSync(raw,{level:9})),chunk('IEND',Buffer.alloc(0))]);
const out=process.argv[2]||'KlingPool/Assets.xcassets/AppIcon.appiconset/icon1024.png';
mkdirSync(dirname(out),{recursive:true});
writeFileSync(out,png);
console.log(`icon: ${out} (${png.length} bytes)`);
