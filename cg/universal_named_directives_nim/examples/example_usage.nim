import std/macros
import named_directives_lib

func price(amount:int,fee=0):int=amount+fee
macro invoice(body:untyped):untyped =
  directiveCall(bindSym"price",body,["amount"],["fee"])
const total=invoice:
  fee 5
  amount 20
doAssert total==25
echo total
