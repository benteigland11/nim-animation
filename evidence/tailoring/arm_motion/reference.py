"""Build the walking arm cycle from the same verified CMU 02_01 take as the torso."""
import sys
from pathlib import Path
import numpy as np

root=Path(__file__).resolve().parent
sys.path.insert(0,str(root.parent/'balance'))
from reference import read

def angles(v):
    d=v/np.linalg.norm(v,axis=1)[:,None]
    return np.degrees(np.arctan2(d[:,2],-d[:,1])),np.degrees(np.arcsin(d[:,0]))

def extract(source):
    points=read(source)
    # Right heel at sample 73. Measure each side from its own heel strike.
    samples=[]
    for side,name in [(-1,'Right'),(1,'Left')]:
        shoulder,elbow,wrist=(points[name+joint] for joint in ('Arm','ForeArm','Hand'))
        upper,spread=angles(elbow-shoulder)
        lower,carry=angles(wrist-elbow)
        length=np.linalg.norm(wrist-elbow,axis=1)+np.linalg.norm(elbow-shoulder,axis=1)
        forward=(wrist-shoulder)[:,2]/length
        phase=(np.arange(len(wrist))-73)/131.5-(0.5 if side>0 else 0)
        samples.append(np.column_stack([phase,upper,lower-upper,side*spread,side*carry,forward]))
    data=np.concatenate(samples)
    def basis(t):
        return np.column_stack([np.ones_like(t)]+[
            fn(2*np.pi*h*t) for h in range(1,5) for fn in (np.cos,np.sin)])
    cycle=np.linspace(0,1,401)
    # Each side and each pass contributes. Discard the setup approach.
    data=data[np.tile(np.arange(len(wrist)),2)>=73]
    fit=np.linalg.lstsq(basis(data[:,0]),data[:,1:],rcond=None)[0]
    curves=basis(cycle)@fit
    np.savetxt(root/'reference.csv',np.column_stack([cycle,curves]),
               fmt='%.7f',delimiter=',',comments='',
               header='phase,upper_deg,elbow_deg,spread_deg,carry_deg,forward_ratio')

if __name__=='__main__':
    extract(sys.argv[1])
