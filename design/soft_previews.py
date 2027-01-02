from PIL import Image,ImageDraw,ImageFont
soft=Image.open('design/A4-A6-Soft.png')
plain=Image.open('design/icon.png')
board=Image.new('RGB',(700,808),'#F3F6FA')
b=ImageDraw.Draw(board)
for y in (328,732):
    b.rectangle((0,y,700,y+75),fill='#172433')
font=ImageFont.truetype('C:/Windows/Fonts/seguisb.ttf',20)
for i,name in enumerate(['Soft    Original','S1    Warm tones','S2    Engraved brim','S3    Teal inlay']):
    im=soft.copy()
    if i:
        im.paste(plain.crop((0,0,1024,532)),(0,0))
    d=ImageDraw.Draw(im)
    def line(points,w,color):
        d.line(points,color,w,joint='curve')
        for x,y in points:
            r=w//2
            d.ellipse((x-r,y-r,x+r,y+r),color)
    def brackets(x,y,a,h,w,color):
        for side in (-1,1):
            line([(512+side*u,v) for u,v in [(x,y-h),(x+a,y),(x,y+h)]],w,color)
    def tick(x,y,k,color):
        line([(x-k,y),(x-k*.26,y+k*.71),(x+k,y-k*.74)],round(k*.55),color)
    def measure(x,n):
        for j in range(n):
            h=30 if j%2==0 else 15
            d.rectangle((x+23*j-5,494-h,x+23*j+5,494),'#C46B12')
    if i==1:
        brackets(222,253,51,47,23,'#D67B15')
        tick(512,242,46,'#244764')
        for x in (151,781): measure(x,5)
    if i==2:
        brackets(105,445,33,26,17,'#924719')
        tick(512,223,53,'#244764')
        measure(443,7)
    if i==3:
        brackets(212,238,58,54,24,'#FFD171')
        tick(512,238,49,'#164861')
        measure(443,7)
        mask=Image.new('L',im.size)
        ImageDraw.Draw(mask).pieslice((-8,34,1032,1074),30,60,255)
        ImageDraw.Draw(mask).ellipse((191,232,833,876),0)
        layer=Image.new('RGBA',im.size,'#27BCB3')
        layer.putalpha(im.getchannel('A'))
        im.paste(layer,(0,0),mask)
    assert im.crop((295,550,729,778)).tobytes()==soft.crop((295,550,729,778)).tobytes()
    if i: im.save('design/Soft-S%d.png'%i)
    x=175+350*(i%2)
    off=404*(i//2)
    b.text((x,30+off),name,font=font,anchor='mm',fill='#092542')
    for n,c,y in [(246,x,190),(24,x-67,366),(32,x-6,366),(48,x+65,366)]:
        icon=im.resize((n,n),Image.Resampling.LANCZOS)
        board.paste(icon,(c-n//2,y+off-n//2),icon)
board.save('design/soft-options.png')
