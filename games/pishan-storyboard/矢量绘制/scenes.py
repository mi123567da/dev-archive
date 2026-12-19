from opening import *
def draw():
 a=D.a;ch=D.shot['ch']
 if ch<=4 or a in ['firstaxe','hear','groove','hold','hammerin','mend','welllight']:return opening(a)
 if ch<11:
  from under import below
  return below(a)
 if ch<=16:
  from repair import acts
  return acts(a)
 from returnhome import last
 return last(a)
