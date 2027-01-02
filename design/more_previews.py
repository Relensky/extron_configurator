from PIL import Image,ImageDraw,ImageFont,ImageChops
base=Image.open('design/icon.png').convert('RGBA')
board=Image.new('RGB',(700,840),'#F3F6FA')
b=ImageDraw.Draw(board)
b.rectangle((0,339,700,419),fill="#172433")
b.rectangle((0,759,700,839),fill='#172433')
navy='#092542'
cream='#FFF2C2'
mint='#48E2CC'
for i,title in enumerate(['A3    Combined mark','A4    Recessed','A5    Shield','A6    Teal accent']):
 im=base.copy()
 d=ImageDraw.Draw(im)
 def line(pts,col,w):
    d.line(pts,col,w,joint='curve')
    for x,y in pts:
        r=w//2
        d.ellipse((x-r,y-r,x+r,y+r),col)
 def arc(a,z,col,w=22):
    d.arc((512-331,554-331,512+331,554+331),a,z,col,w)
 def ticks(x,n):
    for j in range(n):
        h=35 if j%3==0 else 18
        d.rectangle((x+26*j,494-h,x+26*j+9,494),'#BE600B')
 def check(x,y,k,col):
    line([(x-48*k,y),(x-13*k,y+34*k),(x+48*k,y-35*k)],col,round(26*k))
 def vents(x,y,k,col):
    for side in (-1,1):
        line([(512+side*(x+dx*k),y+dy*k) for dx,dy in [(0,-42),(48,0),(0,42)]],col,round(22*k))
 def rim():
    arc(12,48,mint,21)
    arc(53,168,'#6ABFED',21)
 def marks():
    for side in (-1,1):
        for j in range(5):
            x=512+side*(322-25*j)
            h=32 if j%2==0 else 15
            d.rectangle((x-5,494-h,x+5,494),'#BD5D07')
 if i==0:
    marks()
    vents(46,215,.49,navy)
    check(512,215,.50,navy)
    rim()
 if i==1:
    ticks(430,7)
    check(512,221,1.14,navy)
    for side in (-1,1):
        line([(512+side*x,y) for x,y in [(215,187),(289,255),(215,323)]],'#D3720D',28)
    arc(18,54,mint,32)
    arc(60,120,'#65B8E7',32)
    arc(126,162,'#65B8E7',32)
 if i==2:
    marks()
    vents(88,448,.61,navy)
    d.polygon([(512,120),(585,148),(581,232),(565,266),(512,307),(459,266),(443,232),(439,148)],navy)
    check(512,209,.82,cream)
    rim()
 if i==3:
    ticks(430,7)
    vents(224,268,1.02,'#FFDC88')
    check(512,258,1.04,navy)
    mask=Image.new('L',im.size)
    ImageDraw.Draw(mask).pieslice((-8,34,1032,1074),30,60,255)
    ImageDraw.Draw(mask).ellipse((236,278,788,830),0)
    tint=Image.new('RGBA',im.size,'#079C99')
    tint.putalpha(im.getchannel('A'))
    im.paste(tint,(0,0),mask)
 assert not ImageChops.difference(base,im).crop((300,555,724,719)).convert('RGB').getbbox()
 assert not ImageChops.difference(base,im).crop((385,719,639,787)).convert('RGB').getbbox()
 im.save('design/precision-'+str(i+3)+'.png')
 x=175+350*(i%2)
 offset=420*(i//2)
 b.text((x,36+offset),title,font=ImageFont.truetype('C:/Windows/Fonts/seguisb.ttf',21),fill=navy,anchor='mm')
 for n,c,y in [(250,x,201),(24,x-65,379),(32,x-5,379),(48,x+65,379)]:
    icon=im.resize((n,n),Image.Resampling.LANCZOS)
    board.paste(icon,(c-n//2,y+offset-n//2),icon)
board.save('design/precision-more.png')
