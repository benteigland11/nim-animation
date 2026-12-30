## All travel is on the source clock, including the nested mechanisms.
## Use physical indices here. Cam order and reverse returns belong to the drive.
import sculpt/[socketrail,mechanical_rhythm]

const
  gate* = shuttleBank(
    driveBank(3.56,4.21,0.58,[1.8'f32,0.62,1.2,0.83,1.64,0.77,1.1,0.56]),
    driveBank(4.29,5.067,0.49,[0.63'f32,1.57,0.74,1.15,0.87,1.85,1.08,0.69]),true)
  fins* = shuttleBank(
    driveBank(2.69,3.64,0.69,[1.82'f32,0.54,1.12,0.67,1.42,0.79,1.26]),
    driveBank(3.65,4.398,0.37,[0.97'f32,1.55,0.68,1.19,0.58,1.86,0.87]))
  rearm* = shuttleBank(
    driveBank(4.44,4.91,0.57,[0.69'f32,1.31,0.57,1.83,0.94,1.4,0.78]),
    driveBank(5.01,5.712,0.62,[1.7'f32,0.7,1.2,0.86,1.71,0.56,0.98]),true)
  collets* = shuttleBank(
    driveBank(0,1.02,0.64,[1.81'f32,0.57,0.89,1.43,0.71,1.12,0.83,1.69,0.8,1.09]),
    driveBank(1.04,1.86,0.46,[0.69'f32,1.67,0.92,1.39,0.61,1.05,1.82,0.78,1.28,0.59]),true)
  shinLocks* = shuttleBank(
    driveBank(4.029,4.58,0.45,[1.73'f32,0.63,1.08,0.79,1.58]),
    driveBank(4.789,5.359,0.45,[0.68'f32,1.8,0.84,1.46,0.92]))
  ribLocks* = shuttleBank(
    driveBank(3.73,4.386,0.49,[1.63'f32,0.68,1.21,0.85]),
    driveBank(4.91,5.616,0.57,[0.87'f32,1.86,0.65,1.24]),true)
  cuffLocks* = shuttleBank(
    driveBank(3.51,4.206,0.55,[0.63'f32,1.8,0.91,1.32,0.85]),
    driveBank(4.55,5.156,0.46,[1.74'f32,0.64,1.28,0.83,1.18]))
  clutch* = driveBank(2.96,4.226,0.71,
    [1.87'f32,0.7,1.15,0.6,1.37,0.93,1.66,0.58,1.01,1.28,0.82,1.18])
  # A door has two telescoping stages. The second also flares during touchdown.
  quills* = nestedBank(fins,[1.8'f32,0.57,1.07],[0.67'f32,1.18,1.71],0.24,0.048)
  wingTips* = nestedBank(rearm,[0.8'f32,1.74,1.2],[1.8'f32,0.7,1.22],0.22,0.035)
  jaws* = nestedBank(collets,[1.9'f32,0.71,1.18],[0.61'f32,1.07,1.79],0.27,0.029)
  meters* = nestedBank(gate,[1.7'f32,0.68],[0.73'f32,1.85],0.21,0.04)
  shinPins* = nestedBank(shinLocks,[0.6'f32,1.54],[1.78'f32,0.7],0.25,0.042)
  cuffPins* = nestedBank(cuffLocks,[1.81'f32,0.77],[0.63'f32,1.71],0.31,0.054)
  scales* = nestedBank(ribLocks,[0.61'f32,1.74,1.08],[1.92'f32,1.17,0.69],0.26,0.064)

checkRhythm(rhythm(),gate,fins,rearm,collets,shinLocks,ribLocks,cuffLocks,clutch)
checkRhythm(rhythm(),quills,wingTips,jaws,meters,shinPins,cuffPins,scales)
