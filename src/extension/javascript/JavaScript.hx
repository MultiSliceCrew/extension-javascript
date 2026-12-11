package extension.javascript;

#if cpp
import extension.javascript.native.NativeJavaScript;
#end

class JavaScript
{
	public static var supported(get, never):Bool;
	public static var version(get, never):String;
	public static var timeLimit(default, set):Int = 0;
	public static var memoryLimit(default, set):Int = 0;
	public static var memoryUsage(get, never):Float;

	public static var onPrint:Null<String->Void> = null;
	public static var loader:Null<String->Null<String>> = null;

	public static var scripts(default, null):Array<JavaScriptScript> = [];

	static var started:Bool = false;
	static var nextCallback:Int = 1;
	static var callbacks:Map<Int, Array<Dynamic>->Dynamic> = new Map();

	public static function init():Bool
	{
		#if cpp
		if (started)
			return true;
		started = NativeJavaScript.init();
		if (started)
			NativeJavaScript.setHandlers(cpp.Callable.fromStaticFunction(JavaScriptHandlers.call), cpp.Callable.fromStaticFunction(JavaScriptHandlers.load),
				cpp.Callable.fromStaticFunction(JavaScriptHandlers.print));
		return started;
		#else
		return false;
		#end
	}

	public static function run(source:String, ?filename:String):Null<String>
	{
		final script = new JavaScriptScript(filename != null ? filename : "<javascript>");
		final ok = script.execute(source);
		final error = ok ? null : script.lastError;
		script.close();
		return error;
	}

	public static function checkSyntax(source:String, ?filename:String):Null<String>
	{
		#if cpp
		if (!init())
			return "JavaScript is not available";
		final error:String = NativeJavaScript.checkSyntax(source, filename != null ? filename : "<javascript>").toString();
		return error.length > 0 ? error : null;
		#else
		return "JavaScript is only available on native targets";
		#end
	}

	public static function collect():Int
	{
		#if cpp
		return started ? NativeJavaScript.collect() : 0;
		#else
		return 0;
		#end
	}

	@:allow(extension.javascript.JavaScriptScript)
	static function track(script:JavaScriptScript):Void
	{
		if (!scripts.contains(script))
			scripts.push(script);
	}

	@:allow(extension.javascript.JavaScriptScript)
	static function untrack(script:JavaScriptScript):Void
	{
		scripts.remove(script);
	}

	public static function broadcast(functionName:String, ?args:Array<Dynamic>):Array<Dynamic>
	{
		return [for (script in scripts.copy()) if (script.exists(functionName)) script.call(functionName, args)];
	}

	public static function updateAll(elapsed:Float):Void
	{
		for (script in scripts.copy())
			script.update(elapsed);
	}

	public static function closeAll():Void
	{
		for (script in scripts.copy())
			script.close();
	}

	@:allow(extension.javascript.JavaScriptScript)
	static function addCallback(callback:Array<Dynamic>->Dynamic):Int
	{
		final id = nextCallback++;
		callbacks.set(id, callback);
		return id;
	}

	@:allow(extension.javascript.JavaScriptScript)
	static function removeCallback(id:Int):Void
	{
		callbacks.remove(id);
	}

	#if cpp
	static function handleCall(id:Int, args:String):Void
	{
		final callback = callbacks.get(id);
		if (callback == null)
		{
			NativeJavaScript.raiseError("This Haxe function was removed");
			return;
		}

		try
		{
			final list:Dynamic = JavaScriptJson.parse(args);
			final result:Dynamic = callback(Std.isOfType(list, Array) ? list : []);
			NativeJavaScript.returnValue(JavaScriptJson.stringify(result));
		}
		catch (e:Dynamic)
		{
			NativeJavaScript.raiseError(Std.string(e));
		}
	}

	static function handleLoad(name:String):Void
	{
		var source:Null<String> = null;

		try
		{
			if (loader != null)
				source = loader(name);
			#if sys
			else if (sys.FileSystem.exists(name))
				source = sys.io.File.getContent(name);
			else if (sys.FileSystem.exists(name + ".js"))
				source = sys.io.File.getContent(name + ".js");
			#end
		}
		catch (e:Dynamic)
		{
			source = null;
		}

		if (source != null)
			NativeJavaScript.provideModule(source);
	}

	static function handlePrint(line:String):Void
	{
		if (onPrint != null)
			onPrint(line);
		else
			Sys.println(line);
	}
	#end

	static function get_supported():Bool
	{
		#if cpp
		return true;
		#else
		return false;
		#end
	}

	static function get_version():String
	{
		#if cpp
		return NativeJavaScript.version().toString();
		#else
		return "";
		#end
	}

	static function get_memoryUsage():Float
	{
		#if cpp
		return started ? NativeJavaScript.memoryUsage() : 0;
		#else
		return 0;
		#end
	}

	static function set_timeLimit(value:Int):Int
	{
		timeLimit = value < 0 ? 0 : value;
		#if cpp
		NativeJavaScript.setTimeLimit(timeLimit);
		#end
		return timeLimit;
	}

	static function set_memoryLimit(value:Int):Int
	{
		memoryLimit = value < 0 ? 0 : value;
		#if cpp
		NativeJavaScript.setMemoryLimit(memoryLimit);
		#end
		return memoryLimit;
	}
}

#if cpp
@:unreflective
@:noCompletion
class JavaScriptHandlers
{
	public static function call(id:Int, args:cpp.ConstCharStar):Void
	{
		@:privateAccess JavaScript.handleCall(id, args.toString());
	}

	public static function load(path:cpp.ConstCharStar):Void
	{
		@:privateAccess JavaScript.handleLoad(path.toString());
	}

	public static function print(text:cpp.ConstCharStar):Void
	{
		@:privateAccess JavaScript.handlePrint(text.toString());
	}
}
#end
