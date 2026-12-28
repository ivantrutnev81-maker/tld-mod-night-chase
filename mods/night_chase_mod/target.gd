extends StaticBody3D
# Same public callback used on props by CS-16 and the base weapons.
var manager
var key:String
func shot(direction:Vector3,at:Vector3,hits:float=1.0):
	if is_instance_valid(manager):
		manager.register_shot(key,direction,at,hits)

