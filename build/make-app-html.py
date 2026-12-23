"""Builds app/index.html (the Mac app page) from web/index.html (the browser/Claude page).
The Mac app adds native notifications, menu bar status and its own settings text."""
import os
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
s=open(os.path.join(ROOT,'web','index.html'),encoding='utf-8').read()
def rep(a,b):
    global s
    assert s.count(a)==1,a[:60]; s=s.replace(a,b)
rep("new Notification('Daykeep reminder',{body:k.text})","{const nn=new Notification('Daykeep',{body:k.text});nn.onclick=()=>window.daykeepApp&&window.daykeepApp.show()}")
rep("function renderAll(){renderSide();renderMain();updateOS()}",
 "function renderAll(){renderSide();renderMain();updateOS();if(window.daykeepApp){const c=dayCard(dk(),false);window.daykeepApp.status(c?c.tasks.filter(k=>!k.done).length:0,upcoming(3).map(r=>fmtRem(r.k.remindAt)+' · '+r.k.text.slice(0,40)))}}")
rep("const notifStatus=()=>desktopPerm===",
 "const notifStatus=()=>window.daykeepApp?'Daykeep sends Mac notifications for reminders, even with its window closed. It keeps running in the menu bar until you quit it with ⌘Q. If no notification appears, allow Daykeep in System Settings → Notifications.':desktopPerm===")
open(os.path.join(ROOT,'app','index.html'),'w',encoding='utf-8').write(s); print('app/index.html updated from web/index.html')
