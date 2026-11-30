const {Resvg}=require('@resvg/resvg-js');const fs=require('fs');
for(const n of ['observe','course','rent','cover']){const r=new Resvg(fs.readFileSync(n+'.svg','utf8'),{fitTo:{mode:'width',value:600},background:'rgba(0,0,0,0)'});fs.writeFileSync(n+'.png',r.render().asPng());}
