import centroidal_momentum_lib
let start=[MassPoint(kg:1,at:[-1.0,0,0]),MassPoint(kg:1,at:[1.0,0,0])]
var finish=start
finish[0].at[1]= -0.01
finish[1].at[1]=0.01
echo centroidal(start,finish,0.01).angular
