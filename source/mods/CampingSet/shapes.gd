extends Reference

# CampingSet: small helpers that build the props out of plain shapes (no model files needed).


static func mat(color, unshaded = false, emit = 0.0):
	var m = SpatialMaterial.new()
	m.albedo_color = color
	m.roughness = 1.0
	m.metallic_specular = 0.15
	if unshaded:
		m.flags_unshaded = true
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy = emit
	return m


# a box with its middle at pos
static func box(parent, size, pos, material, rot = Vector3()):
	var mi = MeshInstance.new()
	var cube = CubeMesh.new()
	cube.size = size
	mi.mesh = cube
	mi.material_override = material
	mi.translation = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


# a cylinder standing up (rotate it to lay it down), middle at pos
static func cyl(parent, r_top, r_bottom, height, pos, material, rot = Vector3(), sides = 10):
	var mi = MeshInstance.new()
	var c = CylinderMesh.new()
	c.top_radius = r_top
	c.bottom_radius = r_bottom
	c.height = height
	c.radial_segments = sides
	c.rings = 1
	mi.mesh = c
	mi.material_override = material
	mi.translation = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


# a capsule (a rounded cylinder), like a marshmallow
static func pill(parent, radius, mid_height, pos, material, rot = Vector3()):
	var mi = MeshInstance.new()
	var c = CapsuleMesh.new()
	c.radius = radius
	c.mid_height = mid_height
	c.radial_segments = 12
	c.rings = 3
	mi.mesh = c
	mi.material_override = material
	mi.translation = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func ball(parent, radius, pos, material, squash = Vector3(1, 1, 1), segments = 12):
	var mi = MeshInstance.new()
	var s = SphereMesh.new()
	s.radius = radius
	s.height = radius * 2.0
	s.radial_segments = segments
	s.rings = max(4, segments / 2)
	mi.mesh = s
	mi.material_override = material
	mi.translation = pos
	mi.scale = squash
	parent.add_child(mi)
	return mi


# a round beam from a to b (in the parent's space)
static func beam(parent, a, b, radius, material, sides = 8):
	var mi = MeshInstance.new()
	var c = CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = a.distance_to(b)
	c.radial_segments = sides
	c.rings = 1
	mi.mesh = c
	mi.material_override = material
	var up = (b - a).normalized()
	var side = up.cross(Vector3.FORWARD if abs(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	var fwd = side.cross(up).normalized()
	mi.transform = Transform(Basis(side, up, fwd), (a + b) / 2.0)
	parent.add_child(mi)
	return mi


# triangles from a flat list of points (three per triangle); both sides are drawn by the caller's material
static func tris(points, material, parent = null):
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in points:
		st.add_vertex(p)
	st.generate_normals()
	var mesh = st.commit()
	var mi = MeshInstance.new()
	mi.mesh = mesh
	mi.material_override = material
	if parent != null:
		parent.add_child(mi)
	return mi


# the two faces of a quad a, b, c, d (in order round the edge) as four points of triangles
static func quad(out, a, b, c, d):
	out.append_array([a, b, c, a, c, d])


# a material that shows only the inside of a mesh
static func inside_of(material):
	var m = material.duplicate()
	m.params_cull_mode = SpatialMaterial.CULL_FRONT
	return m


static func outside_of(material):
	var m = material.duplicate()
	m.params_cull_mode = SpatialMaterial.CULL_BACK
	return m


# a small texture drawn from text lines of "x" and "." (used for the sleeping Z and the table's icons)
static func glyph_texture(rows, on, off = Color(0, 0, 0, 0)):
	var h = rows.size()
	var w = rows[0].length()
	var img = Image.new()
	img.create(w, h, false, Image.FORMAT_RGBA8)
	img.lock()
	for y in range(h):
		for x in range(w):
			img.set_pixel(x, y, on if rows[y][x] == "x" else off)
	img.unlock()
	var tex = ImageTexture.new()
	tex.create_from_image(img, 0)   # no filter and no mipmaps: crisp pixels, like the game
	return tex
