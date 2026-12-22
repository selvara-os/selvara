#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The sound waves on a taskbar icon move while sound plays, settle to rest when
it stops, stand still afterwards and move again (WhisperMark.qml)."""

import re,subprocess,tempfile,os,sys
from pathlib import Path
Q=Path(__file__).resolve().parents[2]/'packages/distro-shell/src/qml'
t=(Q/'WhisperMark.qml').read_text()
t=t.replace('import org.@DISTRO_ID@.design','import org.selvara.design')
h='''import QtQuick
import org.selvara.design
Item { width: 600; height: 80
  property var seen: []
  WhisperMark { id: m; iconWidth: 120; shown: true; playing: true }
  function levels(){ const out=[]; function walk(i){ if(i.level!==undefined && i.modelData!==undefined) out.push(i.level); for(const c of i.children) walk(c) } walk(m); return out }
  Timer { interval: 80; running: true; repeat: true; property int n: 0
    onTriggered: { n++; const l=levels();
      if(n<20) seen.push(l)
      if(n===20){ const spread=seen.reduce((a,x)=>Math.max(a,Math.abs(x[0]-seen[0][0])),0); console.log("moves", spread>0.05, l.length); m.playing=false }
      if(n===32){ const l2=levels(); console.log("rests", Math.abs(l2[1]-0.48)<0.01, "phase", m.phase.toFixed(3)); seen=[m.phase] }
      if(n===36){ console.log("stopped", m.phase===seen[0]); m.playing=true }
      if(n===50){ console.log("again", m.energy>0.9, m.phase!==seen[0]); Qt.quit() } } }
}'''
d=Path(tempfile.mkdtemp()); (d/'WhisperMark.qml').write_text(t); (d/'H.qml').write_text(h)
r=subprocess.run(['/usr/lib/qt6/bin/qml',str(d/'H.qml')],env=dict(os.environ,QT_QPA_PLATFORM='offscreen',QT_QUICK_BACKEND='software'),capture_output=True,text=True,timeout=40)
print(r.returncode,(r.stdout+r.stderr)[-1500:])
out=r.stdout+r.stderr
sys.exit(0 if all(w in out for w in ('moves true','rests true','stopped true','again true true')) else 1)
