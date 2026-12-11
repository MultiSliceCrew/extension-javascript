package extension.javascript.native;

#if cpp
@:buildXml('<include name="${haxelib:extension-javascript}/project/Build.xml" />')
@:include("hxjavascript/HxJavaScript.h")
extern class NativeJavaScript
{
	@:native("hxjavascript::init")
	static function init():Bool;

	@:native("hxjavascript::setHandlers")
	static function setHandlers(call:cpp.Callable<(Int, cpp.ConstCharStar) -> Void>, load:cpp.Callable<cpp.ConstCharStar->Void>,
		print:cpp.Callable<cpp.ConstCharStar->Void>):Void;

	@:native("hxjavascript::createModule")
	static function createModule(name:cpp.ConstCharStar):Int;

	@:native("hxjavascript::destroyModule")
	static function destroyModule(module:Int):Void;

	@:native("hxjavascript::exec")
	static function exec(module:Int, source:cpp.ConstCharStar, filename:cpp.ConstCharStar):Bool;

	@:native("hxjavascript::eval")
	static function eval(module:Int, expression:cpp.ConstCharStar):Bool;

	@:native("hxjavascript::call")
	static function call(module:Int, name:cpp.ConstCharStar, argsJson:cpp.ConstCharStar):Int;

	@:native("hxjavascript::has")
	static function has(module:Int, name:cpp.ConstCharStar):Bool;

	@:native("hxjavascript::set")
	static function set(module:Int, name:cpp.ConstCharStar, json:cpp.ConstCharStar):Bool;

	@:native("hxjavascript::get")
	static function get(module:Int, name:cpp.ConstCharStar):cpp.ConstCharStar;

	@:native("hxjavascript::registerFunction")
	static function registerFunction(module:Int, name:cpp.ConstCharStar, id:Int):Bool;

	@:native("hxjavascript::checkSyntax")
	static function checkSyntax(source:cpp.ConstCharStar, filename:cpp.ConstCharStar):cpp.ConstCharStar;

	@:native("hxjavascript::result")
	static function result():cpp.ConstCharStar;

	@:native("hxjavascript::error")
	static function error():cpp.ConstCharStar;

	@:native("hxjavascript::returnValue")
	static function returnValue(json:cpp.ConstCharStar):Void;

	@:native("hxjavascript::raiseError")
	static function raiseError(message:cpp.ConstCharStar):Void;

	@:native("hxjavascript::provideModule")
	static function provideModule(source:cpp.ConstCharStar):Void;

	@:native("hxjavascript::setTimeLimit")
	static function setTimeLimit(milliseconds:Int):Void;

	@:native("hxjavascript::setMemoryLimit")
	static function setMemoryLimit(megabytes:Int):Void;

	@:native("hxjavascript::collect")
	static function collect():Int;

	@:native("hxjavascript::memoryUsage")
	static function memoryUsage():Float;

	@:native("hxjavascript::version")
	static function version():cpp.ConstCharStar;

	@:native("hxjavascript::names")
	static function names(module:Int, callables:Bool):cpp.ConstCharStar;
}
#end
