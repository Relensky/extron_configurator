from PIL import Image,ImageDraw,ImageFont,ImageChops
base=Image.open('design/icon.png').convert('RGBA')
board=Image.new('RGB',(900,430),'#F3F6FA')
b=ImageDraw.Draw(board)
b.rectangle((0,350,900,430),fill='#172433')
navy='#092542'
cream='#FFF2C2'
mint='#48E2CC'
for i,title in enumerate(['A    Precision','B    Split finish','C    Circuit']):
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
 if i==0:
    ticks(126,7)
    line([(461,216),(499,254),(567,171)],navy,28)
    for s in (-1,1):
        line([(512+s*x,y) for x,y in [(224,263),(278,307),(224,351)]],cream,21)
    arc(12,60,mint)
    arc(65,168,'#77C6F3')
 if i==1:
    # Tint one section of the gear while retaining the face and edge alpha.
    mask=Image.new('L',im.size)
    ImageDraw.Draw(mask).pieslice((-8,34,1032,1074),0,59,255)
    ImageDraw.Draw(mask).ellipse((236,278,788,830),0)
    tint=Image.new('RGBA',im.size,'#079C99')
    tint.putalpha(im.getchannel('A'))
    im.paste(tint,(0,0),mask)
    d=ImageDraw.Draw(im)
    for s in (-1,1):
        line([(512+s*x,y) for x,y in [(36,182),(72,221),(36,260)]],navy,18)
    line([(498,253),(526,189)],navy,16)
    ticks(407,9)
    line([(768,439),(791,462),(837,420)],cream,18)
 if i==2:
    for s in (-1,1):
        line([(512+s*x,y) for x,y in [(355,565),(310,612),(347,663)]],cream,23)
    line([(190,349),(292,349),(292,258),(232,258)],cream,18)
    line([(292,303),(371,303)],cream,18)
    line([(673,301),(715,343),(797,254)],cream,24)
    d.rounded_rectangle((432,88,592,359),36,'#CE6B0C')
    for j in range(3):
        y=300-72*j
        d.rounded_rectangle((457,y-34,567,y+8),12,cream if j<2 else '#F89A1C')
 face=Image.new('L',im.size)
 ImageDraw.Draw(face).pieslice((236,278,788,830),0,180,255)
 im.paste(base,(0,0),face)
 assert not ImageChops.difference(base,im).crop((302,564,722,696)).convert('RGB').getbbox()
 im.save('design/option-'+chr(65+i)+'.png')
 x=150+300*i
 b.text((x,36),title,font=ImageFont.truetype('C:/Windows/Fonts/seguisb.ttf',21),fill=navy,anchor='mm')
 for n,c,y in [(250,x,201),(24,x-65,390),(32,x-5,390),(48,x+65,390)]:
    icon=im.resize((n,n),Image.Resampling.LANCZOS)
    board.paste(icon,(c-n//2,y-n//2),icon)
board.save('design/logo-options.png')
