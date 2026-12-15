"""Geometry proxy only. This does not run UIKit or verify rendered glyphs."""
from pathlib import Path
from math import cos, sin, radians, isclose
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
    for buttons in (3,4):
        right=width-44*buttons
        compact=right<190
        top=92 if compact else 48
        formats=min(150,right-(8 if compact else 104))
        assert formats>=100 and 4+formats <= right
        if not compact: assert right-96 >= 4+formats
        body=height-top
        rack=width*(.43 if wide else 1)
        stage=body if wide else body*.40
        sheet=min(640,width*(.53 if wide else .96))
        left=width*.98-sheet if wide else (width-sheet)/2
        assert 0<=left<left+sheet<=width and rack>=4*44
        assert not wide or rack<=left
        assert stage+top <= height
        assert top+(0 if wide else stage)<height
    for print_height in sizes[:3]:
        rendered=width*print_height/900
        scroll=max(0,rendered-height)
        assert isclose(rendered/width,print_height/900)
        assert rendered-scroll<=height+1e-6
    w,h=width-20,height-20
    rail=w>h and h>=264 and w-h*.75>=128
    scale=min((w-124 if rail else w)/900,(h if rail else h-104)/sizes[3])
    assert scale>0
    if rail: assert (w-900*scale)/2>=54
    else: assert (h-sizes[3]*scale)/2>=44
    for cd in (False, True):
        closed=min(rack*(.51 if cd else .59),stage*(.78 if cd else .58),310)
        tilt=radians(7 if cd else 0)
        half=closed*(sin(tilt)+cos(tilt))/2
        diameter=closed*(.90 if cd else .96)
        distance=rack*.485
        def extent(x):
            return closed+(min(closed,rack*.35)-closed)*min(1,abs(x)/distance)
        for step in range(101):
            t=step/100
            x=-.21*closed*t if cd else 0
            y=0 if cd else -.3264*closed*t
            assert abs(x)+half<=rack/2 and abs(y)+half<=stage/2
            dx=x+.58*diameter*t if cd else x
            dy=y if cd else y+.68*diameter*t
            assert abs(dx)+diameter/2<=rack/2 and abs(dy)+diameter/2<=stage/2
            for direction in (-1,1):
                old=-direction*distance*t
                new=old+direction*distance
                # Both images must retain size and position as their roles swap.
                small=min(closed,rack*.35)
                assert isclose(extent(old),closed*(1-t)+small*t)
                assert isclose(extent(new),small*(1-t)+closed*t)
                assert isclose(new,direction*distance*(1-t),abs_tol=1e-9)
                assert abs(new)+extent(new)/2 <= rack
                assert isclose(abs(new)/distance,1-t,abs_tol=1e-9)
    side=min(rack*.45,stage*.66,310)
    assert side*.65<=stage/2 and side*.82<=rack/2

assert 'render(height: heights[ratio], scale: 1, interactive: true)' in source
assert 'render(height:height,scale:2).pngData()' in source
