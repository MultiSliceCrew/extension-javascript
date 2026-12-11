package extension.javascript;

#if cpp
import extension.javascript.native.NativeJavaScript;
#end

class JavaScriptScript
{
	public var name(default, null):String;
	public var closed(default, null):Bool = false;
	public var lastError(default, null):Null<String> = null;
	public var onError:Null<String->Void> = null;

	public var callTime(default, null):Float = 0;
	public var totalTime(default, null):Float = 0;
	public var callCount(default, null):Int = 0;
	public var timerCount(default, null):Int = 0;

	public static final HELPERS:Array<String> = [
		"setTimeout", "setInterval", "clearTimeout", "clearInterval", "wait", "timerCount", "clearAllTimers", "require", "console", "print"
	];

	var module:Int = -1;
	var callbackIds:Map<String, Int> = new Map();
	var registered:Array<{name:String, callback:Array<Dynamic>->Dynamic}> = [];
	var objects:Map<String, Dynamic> = new Map();

	public function new(name:String = "<javascript>")
	{
		this.name = name;
		open();
		if (module >= 0)
			JavaScript.track(this);
	}

	function open():Void
	{
		#if cpp
		if (JavaScript.init())
			module = NativeJavaScript.createModule(name);
		if (module < 0 && JavaScript.supported)
			fail(NativeJavaScript.error().toString());
		#end
		if (module < 0 && lastError == null)
			fail(JavaScript.supported ? "Could not create the JavaScript context" : "JavaScript is only available on native targets");
	}

	public static function fromString(source:String, name:String = "<javascript>"):JavaScriptScript
	{
		final script = new JavaScriptScript(name);
		script.execute(source);
		return script;
	}

	#if sys
	public static function fromFile(path:String):JavaScriptScript
	{
		return fromString(sys.io.File.getContent(path), path);
	}
	#end

	public function execute(source:String):Bool
	{
		#if cpp
		if (!active())
			return false;
		if (NativeJavaScript.exec(module, source, name))
			return true;
		fail(NativeJavaScript.error().toString());
		#end
		return false;
	}

	public function eval(expression:String):Dynamic
	{
		#if cpp
		if (!active())
			return null;
		if (NativeJavaScript.eval(module, expression))
			return JavaScriptJson.parse(NativeJavaScript.result().toString());
		fail(NativeJavaScript.error().toString());
		#end
		return null;
	}

	public function call(functionName:String, ?args:Array<Dynamic>):Dynamic
	{
		#if cpp
		if (!active())
			return null;
		final start = haxe.Timer.stamp();
		final status = NativeJavaScript.call(module, functionName, JavaScriptJson.stringify(args != null ? args : []));
		callTime = haxe.Timer.stamp() - start;
		totalTime += callTime;
		callCount++;
		if (status > 0)
			return JavaScriptJson.parse(NativeJavaScript.result().toString());
		if (status < 0)
			fail('$functionName: ' + NativeJavaScript.error().toString());
		#end
		return null;
	}

	public function exists(functionName:String):Bool
	{
		#if cpp
		return active() && NativeJavaScript.has(module, functionName);
		#else
		return false;
		#end
	}

	public function set(variable:String, value:Dynamic):Bool
	{
		#if cpp
		if (!active())
			return false;
		if (NativeJavaScript.set(module, variable, JavaScriptJson.stringify(value)))
			return true;
		fail('$variable: ' + NativeJavaScript.error().toString());
		#end
		return false;
	}

	public function get(variable:String):Dynamic
	{
		#if cpp
		if (!active())
			return null;
		return JavaScriptJson.parse(NativeJavaScript.get(module, variable).toString());
		#else
		return null;
		#end
	}

	public function register(functionName:String, callback:Array<Dynamic>->Dynamic):Bool
	{
		#if cpp
		if (!active() || callback == null)
			return false;

		final previous = callbackIds.get(functionName);
		if (previous != null)
			JavaScript.removeCallback(previous);

		final id = JavaScript.addCallback(callback);
		callbackIds.set(functionName, id);
		if (NativeJavaScript.registerFunction(module, functionName, id))
		{
			registered = registered.filter(entry -> entry.name != functionName);
			registered.push({name: functionName, callback: callback});
			return true;
		}

		JavaScript.removeCallback(id);
		callbackIds.remove(functionName);
		fail('$functionName: ' + NativeJavaScript.error().toString());
		#end
		return false;
	}

	public function registerFunction(functionName:String, callback:Dynamic):Bool
	{
		return register(functionName, args -> Reflect.callMethod(null, callback, args));
	}

	public function update(elapsed:Float):Int
	{
		#if cpp
		if (!active())
			return 0;
		final status = NativeJavaScript.call(module, "__hx_tick", '[$elapsed]');
		if (status > 0)
			timerCount = Std.int(JavaScriptJson.parse(NativeJavaScript.result().toString()) ?? 0);
		else if (status < 0)
		{
			final count:Dynamic = eval("timerCount()");
			timerCount = count == null ? 0 : Std.int(count);
			fail("timer: " + NativeJavaScript.error().toString());
		}
		#end
		return timerCount;
	}

	public function stopTimers():Void
	{
		if (active())
			call("clearAllTimers");
		timerCount = 0;
	}

	public function functions():Array<String>
	{
		#if cpp
		if (!active())
			return [];
		final parsed:Dynamic = JavaScriptJson.parse(NativeJavaScript.names(module, true).toString());
		final list:Array<String> = parsed == null ? [] : [for (name in (parsed : Array<Dynamic>)) Std.string(name)];
		return list.filter(name -> !HELPERS.contains(name) && !callbackIds.exists(name) && !objects.exists(name));
		#else
		return [];
		#end
	}

	public function variables():Array<String>
	{
		#if cpp
		if (!active())
			return [];
		final parsed:Dynamic = JavaScriptJson.parse(NativeJavaScript.names(module, false).toString());
		final list:Array<String> = parsed == null ? [] : [for (name in (parsed : Array<Dynamic>)) Std.string(name)];
		return list.filter(name -> !HELPERS.contains(name) && !objects.exists(name));
		#else
		return [];
		#end
	}

	public function registerObject(objectName:String, object:Dynamic):Bool
	{
		if (!active() || object == null)
			return false;
		final prefix = '__hx_obj_$objectName';
		final getter = register('${prefix}_get', args -> readField(object, Std.string(args[0])));
		final setter = register('${prefix}_set', args ->
		{
			writeField(object, Std.string(args[0]), args[1]);
			return null;
		});
		final caller = register('${prefix}_call', args ->
		{
			final method = Reflect.getProperty(object, Std.string(args[0]));
			if (!Reflect.isFunction(method))
				throw '${args[0]} is not a function of $objectName';
			return Reflect.callMethod(object, method, args.slice(1));
		});
		if (!getter || !setter || !caller)
			return false;
		final source = 'globalThis.$objectName = new Proxy({}, {
	get: function (target, field) {
		if (typeof field !== "string" || field === "then" || field === "toJSON") return undefined;
		var value = ${prefix}_get(field);
		if (value === "__hx_method__") return function () { return ${prefix}_call.apply(null, [field].concat(Array.prototype.slice.call(arguments))); };
		return value;
	},
	set: function (target, field, value) { ${prefix}_set(String(field), value); return true; },
	has: function (target, field) { try { ${prefix}_get(String(field)); return true; } catch (e) { return false; } }
});';
		objects.set(objectName, object);
		return execute(source);
	}

	static function readField(object:Dynamic, field:String):Dynamic
	{
		final value:Dynamic = Reflect.getProperty(object, field);
		if (value == null && !Reflect.hasField(object, field) && Type.getClass(object) != null
			&& Type.getInstanceFields(Type.getClass(object)).indexOf(field) < 0)
			throw 'no field $field';
		return Reflect.isFunction(value) ? "__hx_method__" : value;
	}

	static function writeField(object:Dynamic, field:String, value:Dynamic):Void
	{
		Reflect.setProperty(object, field, value);
	}

	public function reload(source:String):Bool
	{
		if (closed)
			return false;
		final keptFunctions = registered.copy();
		final keptObjects = [for (key in objects.keys()) {name: key, object: objects.get(key)}];
		for (id in callbackIds)
			JavaScript.removeCallback(id);
		callbackIds.clear();
		registered = [];
		objects.clear();
		#if cpp
		if (module >= 0)
			NativeJavaScript.destroyModule(module);
		#end
		module = -1;
		lastError = null;
		timerCount = 0;
		open();
		if (module < 0)
			return false;
		for (entry in keptFunctions)
			if (!StringTools.startsWith(entry.name, "__hx_obj_"))
				register(entry.name, entry.callback);
		for (entry in keptObjects)
			registerObject(entry.name, entry.object);
		return execute(source);
	}

	public function close():Void
	{
		if (closed)
			return;
		closed = true;
		JavaScript.untrack(this);
		for (id in callbackIds)
			JavaScript.removeCallback(id);
		callbackIds.clear();
		#if cpp
		if (module >= 0)
			NativeJavaScript.destroyModule(module);
		#end
		module = -1;
	}

	inline function active():Bool
	{
		return !closed && module >= 0;
	}

	function fail(message:String):Void
	{
		lastError = message;
		if (onError != null)
			onError(message);
	}
}
