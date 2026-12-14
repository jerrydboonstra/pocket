import sys, colorsys
from PIL import Image
src,out,pocket,stitch=sys.argv[1:5]
hx=lambda h:tuple(int(h[i:i+2],16)/255 for i in (1,3,5))
P=colorsys.rgb_to_hls(*hx(pocket)); S=colorsys.rgb_to_hls(*hx(stitch))
im=Image.open(src).convert('RGB'); px=im.load(); W,H=im.size
for y in range(400,H):
  band = y<522
  for x in range(W):
    r,g,b=px[x,y]; h,l,s=colorsys.rgb_to_hls(r/255,g/255,b/255)
    if 0.38<h<0.6 and s>0.04:            # teal stitching -> stitch colour
      k=min(1,s/0.27); nl=l+(max(0,min(1,S[1]+(l-0.49)))-l)*k
      nr,ng,nb=colorsys.hls_to_rgb(S[0],nl,S[2]*k+s*(1-k)); px[x,y]=tuple(int(c*255) for c in (nr,ng,nb)); continue
    if s>0.15: continue
    if y<480 and (l>0.78 or l<0.3): continue   # the cat's paws and their stipple
    if l>0.9: continue                          # background
    ref=0.658 if band else 0.505
    tl=P[1]+(0.05 if band else 0)
    nl=max(0,min(1,tl+(l-ref)*0.9))
    if l>0.78:  # soft edge into the background: blend
      a=(0.9-l)/0.12; nr,ng,nb=colorsys.hls_to_rgb(P[0],nl,P[2]); bg=(r/255,g/255,b/255)
      px[x,y]=tuple(int((a*c+(1-a)*o)*255) for c,o in zip((nr,ng,nb),bg)); continue
    nr,ng,nb=colorsys.hls_to_rgb(P[0],nl,P[2]); px[x,y]=tuple(int(c*255) for c in (nr,ng,nb))
im.save(out)
