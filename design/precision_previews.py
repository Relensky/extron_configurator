from PIL import Image,ImageDraw,ImageFont,ImageChops
base=Image.open('design/icon.png').convert('RGBA')
board=Image.new('RGB',(900,430),'#F3F6FA')
b=ImageDraw.Draw(board)
b.rectangle((0,350,900,430),fill='#172433')
navy='#092542'
cream='#FFF2C2'
mint='#48E2CC'
for i,title in enumerate(['A    Original','A1    Tonal details','A2    Brim detail']):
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
    ticks(430,7)
    line([(464,224),(500,260),(560,192)],navy,28)
    for side in (-1,1):
        line([(512+side*x,y) for x,y in [(217,220),(264,261),(217,302)]],'#C45D08',22)
    arc(15,54,mint,18)
    arc(59,165,'#65B8E7',18)
 if i==2:
    for side in (-1,1):
        for j in range(5):
            x=512+side*(318-28*j)
            h=31 if j%2==0 else 16
            d.rectangle((x-5,494-h,x+5,494),'#C76A0A')
        line([(512+side*x,y) for x,y in [(70,421),(97,446),(70,471)]],navy,14)
    line([(478,442),(502,465),(544,421)],navy,15)
    # Tint a single gear tooth and the band directly below it.
    mask=Image.new('L',im.size)
    ImageDraw.Draw(mask).pieslice((-8,34,1032,1074),30,60,255)
    ImageDraw.Draw(mask).ellipse((236,278,788,830),0)
    tint=Image.new('RGBA',im.size,'#079C99')
    tint.putalpha(im.getchannel('A'))
    im.paste(tint,(0,0),mask)
 assert not ImageChops.difference(base,im).crop((300,555,724,719)).convert('RGB').getbbox()
 assert not ImageChops.difference(base,im).crop((385,719,639,787)).convert('RGB').getbbox()
 im.save('design/precision-'+str(i)+'.png')
 x=150+300*i
 b.text((x,36),title,font=ImageFont.truetype('C:/Windows/Fonts/seguisb.ttf',21),fill=navy,anchor='mm')
 for n,c,y in [(250,x,201),(24,x-65,390),(32,x-5,390),(48,x+65,390)]:
    icon=im.resize((n,n),Image.Resampling.LANCZOS)
    board.paste(icon,(c-n//2,y-n//2),icon)
board.save('design/precision-options.png')
