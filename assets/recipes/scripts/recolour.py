import sys, colorsys
from PIL import Image
src, out, target = sys.argv[1], sys.argv[2], sys.argv[3]
im=Image.open(src).convert('RGB'); px=im.load(); W,H=im.size
ref=colorsys.rgb_to_hls(0x5c/255,0x9e/255,0x91/255)
if target!='none':
    t=tuple(int(target[i:i+2],16)/255 for i in (1,3,5)); T=colorsys.rgb_to_hls(*t)
for y in range(395,H):
    for x in range(W):
        r,g,b=px[x,y]; h,l,s=colorsys.rgb_to_hls(r/255,g/255,b/255)
        if not (0.38<h<0.6 and s>0.04): continue
        if y<445:  # the teal glow on the band's top edge: make it the band's grey
            nr,ng,nb=colorsys.hls_to_rgb(h,l,0)
        elif target=='none':
            continue
        else:      # the stitching
            k=min(1,s/ref[2])
            nl=max(0,min(1,T[1]+(l-ref[1])))
            nl=l+(nl-l)*k
            nr,ng,nb=colorsys.hls_to_rgb(T[0],nl,T[2]*k)
        px[x,y]=(int(nr*255),int(ng*255),int(nb*255))
im.save(out)
