"""Plot sampled road speeds. Never draw across the time jump in the last cut."""
import sys
import numpy as np
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.lines import Line2D

data = np.genfromtxt(sys.argv[1], delimiter=',', names=True)
t = data['edit_s']
source = data['source_s']
apex = np.argmin(abs(source-15))
gt=data['gt_road_mph']
rescue=data['truck_road_mph']
skip=data["skip_s"][-1]
cut=np.flatnonzero(data["skip_s"])[0]
action=max(gt)>100
limit=140 if action else 100
bg, ink, secondary = '#101922', '#eef2f3', '#b5c5d2'
red, blue, gold = '#ff7058', '#62cedb', '#f7ce83'
fig = plt.figure(figsize=(12, 6.7), facecolor=bg)
ax = fig.add_axes([.077,.21,.882,.56],facecolor=bg)
fig.text(.075,.915,'CROSSING    /    EIGHTH AVENUE' if action else 'CROSSING    /    OVERTAKE',color=gold,fontsize=11,weight='bold')
fig.text(.075,.837,'Road speed through the chase',color=ink,fontsize=23,weight='bold')
for start,end in [(0,cut),(cut,len(t))]:
    section=slice(start,end)
    ax.plot(t[section],gt[section],color=red,lw=2.9)
    ax.plot(t[section],rescue[section],color=blue,lw=2.9)
ramp=(source>=10.5)&(source<=19.5)
ax.plot(t[ramp],data['gt_screen_longitudinal_mph'][ramp],lw=2,color=gold,ls=(0,(4,3)))
for start,stop,opacity in [(12.5,17.5,.055),(14,16,.092)]:
    ax.axvspan(np.interp(start,source,t),np.interp(stop,source,t),color=gold,alpha=opacity)
ax.axvline(t[cut],color=secondary,lw=1,ls=(0,(2,4)))
duration = t[-1] + t[1]
ax.set_xlim(0,duration)
ax.set_ylim(-3,limit)
ax.set_xticks(np.arange(0,duration+.001,5))
ax.set_yticks(np.arange(0,limit+1,20))
ax.grid(axis='y',alpha=.15,color=secondary)
ax.tick_params(colors=secondary,length=0,pad=9)
ax.spines[:].set_visible(False)
ax.set_ylabel('mph',color=secondary,rotation=0,labelpad=22)
ax.set_xlabel('Time in the film  (seconds)',color=secondary,labelpad=10)
opening=max(gt[:84])
playback=data['gt_screen_longitudinal_mph'][apex]
for x,y,label,colour in [(5,opening+5,f'{opening:.0f} mph',red),
                         (2,rescue[0]-10,f'{rescue[0]:.0f} mph',blue),
                         (t[apex],gt[apex]+6,f'{gt[apex]:.0f} mph in flight',red),
                         (t[apex],playback+9,f'{playback:.0f} mph',gold),
                         ((duration+t[cut])/2,rescue[-1]+6,f'{rescue[-1]:.0f} mph',blue),
                         (t[cut]-2.7,25,f'{skip:.1f} s later →',secondary)]:
    ax.text(x,y,label,color=colour,ha='center',weight='bold',fontsize=10)
legend=[Line2D([0],[0],color=c,lw=2.6,ls=ls,label=label) for c,ls,label in
        [(red,'-','Ford GT'),(blue,'-','Breakwater'),(gold,'--','GT playback speed')]]
fig.legend(handles=legend,ncol=3,loc='upper right',bbox_to_anchor=(.965,.899),labelcolor=ink,frameon=False,fontsize=10)
fig.text(.075,.045,'Speeds include off-camera travel. Vertical motion is excluded. The last cut skips part of the truck’s acceleration.',color=secondary,fontsize=10)
fig.savefig(sys.argv[2],dpi=160)
