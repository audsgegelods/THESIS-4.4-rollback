extends Node

@export var template: Texture2D
@export_enum("Image Metrics", "Per Pixel", "Chamfer Distance") var comparison_mode: int
@export var threshold: float # average allowable pixel error (i.e 10 = average of 10 px distance)
var base_img: Image
var base_bm: BitMap
var base_dt: PackedFloat32Array
var timer: Timer
# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	base_img = template.get_image()
	base_img = normalize(base_img)
	base_img.resize(128, 128)
	base_bm = generate_bitmap(base_img)
	base_dt = chamfer_distance_transform(base_bm)
	
	timer = Timer.new()
	timer.wait_time = 1.0
	timer.one_shot = false
	timer.timeout.connect(compare)
	add_child(timer)
	timer.start()
	
	pass # Replace with function body.


func compare() -> void:
	var to_compare: Image = get_parent().get_texture().get_image()
	var similarity: float
	if to_compare:
		to_compare = normalize(to_compare)
		to_compare.resize(128,128)
		match comparison_mode:
			0: # Calculates magnitude of error between ideal and actual "pixels are off by this much"
					var img_metrics: Dictionary = base_img.compute_image_metrics(to_compare,true)
					print(img_metrics["root_mean_squared"])
					similarity = (1.0 - img_metrics["root_mean_squared"]/255)
					print("Similarity = ", similarity)
			1: # Calculates raw pixel error "this many pixels are off"
				var num_match: float = 0
				var total: float = base_img.get_width() * base_img.get_height()
				for x in base_img.get_width():
					for y in base_img.get_height():
						if base_img.get_pixel(x,y) == to_compare.get_pixel(x,y):
							num_match += 1
				similarity = num_match/total
				print("Similarity = ", similarity)
			2:  #Check Chamfer Distance
				var cmp_bm := generate_bitmap(to_compare)
				var cmp_dt := chamfer_distance_transform(cmp_bm)
				var a := dt_comparison(base_dt, cmp_bm)
				var b := dt_comparison(cmp_dt, base_bm)
				print("fg pixels  base: ", base_bm.get_true_bit_count()," ", cmp_bm.get_size(), "  cmp: ", cmp_bm.get_true_bit_count(), "  of ", cmp_bm.get_size())
				print("a=", a, "  b=", b, "  threshold=", threshold)
				var mean_distance: float = 0.5 * (a + b)
				similarity = 1.0 - clampf(mean_distance / threshold, 0.0, 1.0)
				print("Similarity = ", similarity)
	else:
		print("No comparison image")
		
	pass

func white_to_transparent(img: Image) -> void:
	for x in img.get_width():
		for y in img.get_height():
			if img.get_pixel(x,y) == Color.WHITE:
				img.set_pixel(x,y,Color.TRANSPARENT)

# Image will not properly generate a bitmap w/ alpha, so convert all unwated white pixels to transparent ones				
func generate_bitmap(img: Image) -> BitMap:
	var bm: BitMap = BitMap.new()
	var temp_img: Image = img
	bm.create_from_image_alpha(temp_img)
	return bm

# Generate a distance map to which we can run comparisons on
func chamfer_distance_transform(bm: BitMap) -> PackedFloat32Array:
	var size: Vector2i = bm.get_size()
	var distance_transform := PackedFloat32Array()
	
	#initialize
	distance_transform.resize(size.x * size.y)
	distance_transform.fill(1e9) # pixels infinitely far from features
	
	for x in size.x:
		for y in size.y:
			if bm.get_bit(x,y):
				distance_transform[y * size.x + x] = 0.0 # pixels have distance 0 from themselves
	
	# 3-4 Chmafer distance, weights diagonals by 4 and hori/verts by 3 to approximate euclidean distance
	#pass 1
	for y in size.y:
		for x in size.x:
			var dx: int = y * size.x + x
			if x > 0:
				distance_transform[dx] = min(distance_transform[dx], distance_transform[dx - 1] + 3)
			if y > 0:
				distance_transform[dx] = min(distance_transform[dx], distance_transform[(y-1) * size.x + x] + 3)
			if x > 0 and y > 0:
				distance_transform[dx] = min(distance_transform[dx],distance_transform[(y-1) * size.x + x-1] + 4)
			if x < size.x - 1 and y > 0:
				distance_transform[dx] = min(distance_transform[dx],distance_transform[(y-1) * size.x + x+1] + 4)
	
	#pass 2
	for y in range(size.y - 1, -1, -1):
		for x in range(size.x - 1, -1, -1):
			var dx: int = y * size.x + x
			if x < size.x - 1:
				distance_transform[dx] = min(distance_transform[dx], distance_transform[dx + 1] + 3)
			if y < size.y - 1:
				distance_transform[dx] = min(distance_transform[dx], distance_transform[(y+1) * size.x + x] + 3)
			if x < size.x - 1  and y < size.y - 1:
				distance_transform[dx] = min(distance_transform[dx],distance_transform[(y+1) * size.x + x+1] + 4)
			if x > 0 and y < size.y - 1:
				distance_transform[dx] = min(distance_transform[dx],distance_transform[(y+1) * size.x + x-1] + 4)
	
	for i in distance_transform.size():
		distance_transform[i] /= 3.0
	
	return distance_transform

func dt_comparison(dt: PackedFloat32Array, bm:BitMap) -> float:
	var size: Vector2i = bm.get_size()
	var total: float = 0.0
	var count: int = 0
	for y in size.y:
		for x in size.x:
			if bm.get_bit(x,y):
				total += dt[y * size.x + x]
				count += 1
	if count == 0: #empty mask
		return float(size.x)
	return total/count


func normalize(img: Image) -> Image:
	var temp_img: Image = img.duplicate()
	temp_img.convert(Image.FORMAT_RGBA8)
	#Set white to transparent so we can use get_rect
	white_to_transparent(temp_img)
	var img_bb: Rect2i = temp_img.get_used_rect()
	var crop_img: Image = temp_img.get_region(img_bb)
	
	#apply to a "canon" canvas
	var canon: float = 128
	var canvas := Image.create_empty(canon, canon, false, Image.FORMAT_RGBA8)
	
	#scale cropped to canvas
	var scale: float = canon / maxf(crop_img.get_width(), crop_img.get_height())
	crop_img.resize(maxi(1, roundi(crop_img.get_width()*scale)), maxi(1, roundi(crop_img.get_height()*scale)))
	var offset: Vector2i = (Vector2i(canon, canon) - crop_img.get_size()) / 2
	canvas.blit_rect(crop_img, Rect2i(Vector2i.ZERO, crop_img.get_size()), offset)
	
	return canvas
	
