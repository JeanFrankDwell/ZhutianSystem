extends Node
## 按需在当前电脑运行一次 llama。模型和提示不打进游戏包，不启动常驻服务。
const MODEL := "D:/Gemma/gemma-4-26B-A4B-it-qat-UD-Q4_K_XL.gguf"
const TIMEOUT_MS := 90000
var _cancel := Semaphore.new()
var worker: Thread
var recipient: WeakRef
var speakers: Array=[]

func _ready() -> void:
	set_process(false)

func _executable() -> String:
	return OS.get_environment("LOCALAPPDATA").path_join("Microsoft/WindowsApps/llama.exe")

func available() -> bool:
	return OS.get_name()=="Windows" and FileAccess.file_exists(MODEL) and FileAccess.file_exists(_executable())

func write_scene(stage:Control,w:WorldInstance,story:Dictionary) -> bool:
	if worker!=null or not available():
		return false
	if w == null or not is_instance_valid(stage):
		return false
	for key in ["cast", "names"]:
		if not story.get(key) is Array or story[key].size() != 2:
			return false
	var lines = story.get("lines")
	if not lines is Array or lines.is_empty() or not lines[0] is Array or lines[0].size() < 2:
		return false
	if not story.has_all(["day", "place", "title"]):
		return false
	var profiles: Array=[]
	for id in story.cast:
		var person:=w.get_character(str(id))
		if person==null: return false
		var past: Array=[]
		for item in person.memories:
			if int(item.get("world_time",0))>=int(story.day): continue
			var text:=w.display_text(str(item.get("text","")))
			if text=="" or "修为 +" in text: continue
			past.append(text.left(42))
		profiles.append("%s，%s，%s，往事：%s" % [person.name,person.gender_label(),person.personality,"；".join(past.slice(-2))])
	var prompt := "你在写仙侠人物对白。甲是%s。乙是%s。地点%s，题目%s。情境：%s。%s。结合双方性格和过往，写出两人不同的说话习惯和真实动机。严格按乙、甲、乙、甲顺序，每人轮流说两句。每行只输出乙：台词或甲：台词，每句十至三十个汉字，勿加旁白、引号和编号，勿编造奖励、胜败、死亡、境界或改变事实。" % [profiles[0],profiles[1],story.place,story.title,story.lines[0][1],"此刻即将切磋，还未动手" if story.has("during") else "这是日常交谈，不打斗"]
	var exe := _executable()
	var args := PackedStringArray(["cli","-m",MODEL,"-ngl","14","-c","2048","-n","320","-st","-rea","off","--simple-io","--no-display-prompt","--color","off","-p",prompt.replace("\\","").replace('"','').replace("\n"," ").left(1050)])
	speakers=story.names.duplicate()
	recipient=weakref(stage)
	_cancel = Semaphore.new()
	worker=Thread.new()
	if worker.start(_generate.bind(exe,args,_cancel))!=OK:
		worker=null
		return false
	set_process(true)
	return true

static func _generate(exe:String,args:PackedStringArray,cancel:Semaphore) -> String:
	# Windows 的默认控制台编码可能是 GBK。按字节读完整输出后统一解码 UTF-8。
	var job:=OS.execute_with_pipe(exe,args,false)
	if job.is_empty(): return ""
	var deadline := Time.get_ticks_msec() + TIMEOUT_MS
	var output:=PackedByteArray()
	while true:
		if cancel.try_wait() or Time.get_ticks_msec() >= deadline:
			if OS.is_process_running(job.pid):
				OS.kill(job.pid)
			return ""
		var chunk:PackedByteArray=job.stdio.get_buffer(4096)
		var err:PackedByteArray=job.stderr.get_buffer(4096)
		if not chunk.is_empty() and output.size()<65536: output.append_array(chunk)
		if chunk.is_empty() and err.is_empty():
			if not OS.is_process_running(job.pid):
				output.append_array(job.stdio.get_buffer(4096))
				break
			OS.delay_msec(50)
	# llama 的命令行会按字节截断回显的长提示，跳过整行再解码。
	var start:=0
	for i in range(1,output.size()-1):
		if output[i-1]==10 and output[i]==62 and output[i+1]==32:
			start=output.find(10,i+2)+1
			break
	return output.slice(start).get_string_from_utf8()

static func parse(output:String,names:Array=[]) -> Array:
	var lines: Array=[]
	var rx:=RegEx.create_from_string(r"^([甲乙])\s*[：:]\s*(.+)$")
	var invalid := RegEx.create_from_string(r"[a-zA-Z_{}\[\]<>�]")
	for raw in output.split("\n"):
		var row:=raw.strip_edges().replace("**","")
		for i in names.size():
			if row.begins_with(names[i]):
				row=("甲" if i==0 else "乙")+row.substr(str(names[i]).length())
		var m:=rx.search(row)
		if m==null: continue
		var phrase:=m.get_string(2).strip_edges().trim_prefix("“").trim_suffix("”")
		if WorldInstance.contains_payload(phrase) or phrase.length()>46 or phrase.length()<2 or invalid.search(phrase)!=null: continue
		var seat:=0 if m.get_string(1)=="甲" else 1
		if lines.size()>0 and seat==lines.back()[0]:
			if str(lines.back()[1]).length()+phrase.length()<=50: lines.back()[1]+=phrase
			continue
		lines.append([seat,phrase])
		if lines.size()==4: break
	return lines if lines.size() >= 2 and lines[0][0] == 1 else []

func _process(_delta:float) -> void:
	if worker==null or worker.is_alive(): return
	var reply:String=worker.wait_to_finish()
	worker=null
	set_process(false)
	var stage=recipient.get_ref()
	if is_instance_valid(stage) and stage.is_visible_in_tree():
		stage.receive_scene(parse(reply,speakers))

func _exit_tree() -> void:
	if worker!=null:
		_cancel.post()
		worker.wait_to_finish()
		worker=null
