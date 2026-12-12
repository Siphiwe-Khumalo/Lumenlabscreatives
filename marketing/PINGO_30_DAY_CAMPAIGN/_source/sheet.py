import json,sys
from PIL import Image,ImageDraw
jobs=json.load(open('jobs.json'))
a,b=int(sys.argv[1]),int(sys.argv[2]); out=sys.argv[3]
sel=[j for j in jobs if a<=j['n']<=b]; W,Hh=360,640; cols=6
rows=(len(sel)+cols-1)//cols
sh=Image.new('RGB',(cols*W+(cols+1)*8,rows*Hh+(rows+1)*8),'#888')
for i,j in enumerate(sel):
    im=Image.open(j['png']).convert('RGB').resize((W,Hh))
    d=ImageDraw.Draw(im)
    d.line([(0,160/3),(W,160/3)],fill='red'); d.line([(0,1480/3),(W,1480/3)],fill='red'); d.line([(W-140/3,0),(W-140/3,Hh)],fill='red')
    d.text((6,6),str(j['n']),fill='red')
    sh.paste(im,(8+(i%cols)*(W+8),8+(i//cols)*(Hh+8)))
sh.save(out)
