## Finger choreography for an empty-handed catch. All times are local seconds.
import ./handrig
export handrig

type
  Snatch* = object
    lift,extend,fold,clasp,loosen,rest:float32
    edge:bool
  FingerAction* = object
    pose*:HumanHandPose
    closure*:float32  ## Mean finger effort for sound, excluding wrist travel.

func snatch*(lift,extend,fold,clasp,loosen,rest:float32):Snatch =
  if not (isFinite(extend-lift) and isFinite(clasp-fold) and isFinite(rest-loosen) and
          lift<extend and extend<=fold and fold<clasp and clasp<=loosen and loosen<rest):
    raise newException(ValueError,"Expected lift < extend <= fold < clasp <= loosen < rest")
  Snatch(lift:lift,extend:extend,fold:fold,clasp:clasp,loosen:loosen,rest:rest)

template snatchCue*(lift,extend,fold,clasp,loosen,rest:static[float32]):Snatch =
  const cue=snatch(lift,extend,fold,clasp,loosen,rest)
  cue

func pinchEdge*(cue:Snatch):Snatch =
  ## Lead with thumb and index for a thin edge. Keep the ulnar fingers
  ## cupped while reaching and let them close after the index.
  result=cue
  result.edge=true

func sample*(cue:Snatch,s:float32):FingerAction =
  ## Index leads extension. The little finger normally leads recoil,
  ## with the index leading instead for pinchEdge. The last joints drag
  ## behind the knuckles. Returning to the initial pose cancels both waves.
  if not isFinite(s):raise newException(ValueError,"Expected finite local time")
  let up=(s-cue.lift)/(cue.extend-cue.lift)
  let down=(s-cue.fold)/(cue.clasp-cue.fold)
  let outPhase=(s-cue.loosen)/(cue.rest-cue.loosen)
  result.pose=defaultHumanHandPose()
  # Open the first web space at the saddle joint. Turn the pad toward
  # the index before bending the tip, then release it in reverse order.
  let span=cascadeCurl(up,1)*(1-cascadeCurl(outPhase,1))
  let oppose=cascadeCurl(down,if cue.edge:0 else:2)*(1-cascadeCurl(outPhase,1))
  let pad=cascadeCurl(down,if cue.edge:1 else:3)*(1-cascadeCurl(outPhase,0))
  let web=if cue.edge:span-0.32'f32*(span-oppose) else:span
  result.pose.thumbMeta=joint(12-2*span+22*oppose,34*web-21*oppose,4-9*span+21*oppose)
  result.pose.thumbProx=joint(6-9*span+16*oppose,8*(span-oppose))
  result.pose.thumbDist=joint(7-4*span+19*pad)
  if cue.edge:
    result.pose.thumbMeta.spread-=10*oppose
    result.pose.thumbMeta.twist+=6*oppose
  template finger(i:static[int],prox,mid,tip:untyped) =
    block:
      let lift=cascadeCurl(up,i)
      let relax=1-cascadeCurl(outPhase,i)
      let reach=lift*relax
      let order=if cue.edge:i else:3-i
      let curl=cascadeCurl(down,order)*relax
      let hook=cascadeCurl((down-0.12'f32)/0.88'f32,order)*relax
      let n=i.float32
      let fan=[7'f32,1,-3,-8][i]
      let spread=[-3'f32,0,3,7][i]
      result.pose.prox=joint(14+2*n-(19-n)*reach+(27+5*n)*curl,spread+fan*(reach-curl))
      result.pose.mid=joint(15+4*n-(12+2*n)*reach+(48+4*n)*hook)
      result.pose.tip=joint(5+2*n-4*reach+(17+2*n)*hook)
      if cue.edge:
        let cup=reach-curl
        result.pose.prox.flex+=[3'f32,12,23,30][i]*cup+[10'f32,19,21,20][i]*curl
        result.pose.prox.spread-=[8'f32,1,-4,-10][i]*cup-[4'f32,0,1,3][i]*curl
        result.pose.mid.flex+=[6'f32,17,29,35][i]*(reach-hook)+[9'f32,13,13,12][i]*hook
        result.pose.tip.flex+=[2'f32,5,8,9][i]*(reach-hook)+9*hook
      result.closure+=0.125'f32*(curl+hook)
  finger(0,indexProx,indexMid,indexDist)
  finger(1,middleProx,middleMid,middleDist)
  finger(2,ringProx,ringMid,ringDist)
  finger(3,pinkyProx,pinkyMid,pinkyDist)
