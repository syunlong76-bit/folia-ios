"""Geometry proxy only. This does not run UIKit or verify rendered glyphs."""
from pathlib import Path
import re
import sys

source = (Path(__file__).resolve().parents[1]/"Sources/StoreEdition/StorePrint.swift").read_text()
sizes = list(map(int,re.search(r'let heights: \[CGFloat\] = \[([\d, ]+)\]',source)[1].split(',')))
profiles = re.findall(r'\((\d+), (\d+), (0\.\d+)\), // (.+)',source)
cases = re.split(r'^            case \d+: // ',source.split('switch index {')[1].split('default: break')[0],flags=re.M)[1:]
assert sizes == [1380,1200,1600,2000] and len(cases) == len(profiles) == 20
assert 'min(1.5,' not in source
if len(sys.argv)>1:
    from PIL import Image,ImageDraw
    atlas=Image.new('RGB',(1000,10*162),'#20202a')
    draw=ImageDraw.Draw(atlas)
def numbers(pattern):
    return tuple(map(float,re.search(pattern,case).groups()))
for i,(case,profile) in enumerate(zip(cases,profiles)):
    start,depth,share=map(float,profile[:3])
    assert case.startswith(profile[3]+'\n')
    x,y,w,d,cols=numbers(r'list\((\d+), (\d+), (\d+), (\d+), (\d+),')
    assert (y,d)==(start,depth)
    end=start+depth
    ax,ay,aw,ad=numbers(r'albumText\(CGRect\(x: (\d+), y: (\d+), width: (\d+), height: (\d+)')
    rx,ry,rw,rs=numbers(r'type\(rights, (\d+), (\d+), (\d+), (\d+)')
    assert end<=ay and ay+ad<=ry
    for j,h in enumerate(sizes):
        delta=h/1.5-920
        listing=min(.44,.78-share)
        bottom=866 if i==17 else 896
        def pos(t):
            if t<=24: return t
            if t<start: return t+delta*share*(t-24)/(start-24)
            if t<end: return t+delta*(share+listing*(t-start)/depth)
            if t<bottom: return t+delta*(share+listing+(1-share-listing)*(t-end)/(bottom-end))
            return t+delta
        assert all(pos(k)<pos(k+1) for k in range(920))
        assert abs(1.5*pos(920)-h)<.01 and pos(24)==24
        assert 0<=h-1.5*pos(ry+rs*1.1)<120
        assert pos(start)<pos(end)<=pos(ay)<pos(ay+ad)<=pos(ry)
        assert all(0<=left<left+width<=600 for left,width in [(x,w),(ax,aw),(rx,rw)])
        for count in [1,6,10,12,13,16,30,80]:
            columns=max(1 if h/1.5>1100 and count<=12 else int(cols),min(3,(count+13)//14))
            rows=(count+columns-1)//columns
            assert (pos(end)-pos(start))/rows>0
        print(f'{i+1:02} {profile[3]} {h} 曲目 {pos(y)*1.5:.1f}–{pos(end)*1.5:.1f} 文案 {pos(ay)*1.5:.1f}–{pos(ay+ad)*1.5:.1f} 版权底距 {h-pos(ry+rs*1.1)*1.5:.1f}')
        if len(sys.argv)==1: continue
        ox=(i//10)*500+j*122+30
        oy=(i%10)*162+5
        if j==0: draw.text((ox-24,oy),str(i+1),fill='white')
        def box(a,b,c,e,color):
            draw.rectangle((ox+a*.11,oy+pos(b)*.11,ox+(a+c)*.11,oy+pos(b+e)*.11),fill=color)
        box(0,0,600,920,'#eee8dc')
        for a,b,c,e in re.findall(r'photo\(\.\w+, (\d+), (\d+), (\d+), (\d+),',case):
            box(*map(float,[a,b,c,e]),'#8ba09c')
        for a,b,c,e in re.findall(r'type\([^,]+, (\d+), (\d+), (\d+), (\d+),',case):
            box(*map(float,[a,b,c,e]),'#3d4048')
        box(x,y,w,d,'#d69257')
        box(ax,ay,aw,ad,'#6671a0')
if len(sys.argv)>1: atlas.save(sys.argv[1])

# Safe-area dimensions, excluding system insets. Check portrait and landscape separately.
for width,height in [(320,548),(393,759),(430,838),(568,300),(724,369),(780,380),(768,976),(1024,728)]:
    wide=width>height
    body=height-50-(0 if wide else 48)
    rack=width*(.43 if wide else 1)
    stage=body-48 if wide else body*.36
    sheet=min(440,width*(.53 if wide else .94))
    left=width*.98-sheet if wide else (width-sheet)/2
    assert 0<=left<left+sheet<=width and rack>=4*44
    assert not wide or rack<=left
    assert stage+50<=height-46
    side=min(rack*.45,stage*.66,310)
    assert side*.65<=stage/2 and side*.82<=rack/2
    assert 4+min(160,width-150)<=width-144
assert 'render(height: heights[ratio], scale: 1, interactive: true)' in source
assert 'render(height:height,scale:2).pngData()' in source
