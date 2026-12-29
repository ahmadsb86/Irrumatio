class_name ArmWindup
extends RefCounted

## How far a throw being charged has drawn the first-person arm back over the shoulder
## (HandMoves.drawn). PlayerInput sets it, ViewmodelMotion shows it. Owning peer only.

## 0..1
var amount := 0.0
