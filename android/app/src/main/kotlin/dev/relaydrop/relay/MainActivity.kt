package dev.relaydrop.relay

import android.app.*
import android.content.*
import android.os.*
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val folders by lazy { FolderAccess(this) }
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (!folders.handle(requestCode, resultCode, data)) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }
    private var asked = false
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger,"relay/background")
        TransferService.bridge = channel
        channel.setMethodCallHandler { call, result ->
            try {
                val service = Intent(this,TransferService::class.java)
                when(call.method) {
                    "pickTree", "destination" -> folders.choose(call.method == "pickTree", result)
                    "space" -> result.success(filesDir.usableSpace)
                    "stop" -> {stopService(service);result.success(null)}
                    "progress" -> {
                        if (Build.VERSION.SDK_INT >= 33 && !asked && checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS)!=android.content.pm.PackageManager.PERMISSION_GRANTED) {
                            asked=true
                            requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),300)
                        }
                        service.putExtra("percent",call.argument<Int>("percent")?:0)
                            .putExtra("paused",call.argument<Boolean>("paused")?:false)
                        if(Build.VERSION.SDK_INT>=26) startForegroundService(service) else startService(service)
                        result.success(null)
                    }
                    "export" -> {
                        val path=call.argument<String>("path")!!
                        val src=File(call.argument<String>("file")!!)
                        Thread {
                            try {
                                val target = call.argument<String>("folder")
                                val out = if (target == null) saveFile(src, path) else folders.export(src, path, target)
                                runOnUiThread{result.success(out)}
                            } catch(e:Exception){runOnUiThread{result.error("save",e.message,null)}}
                        }.start()
                    }
                    else -> result.notImplemented()
                }
            } catch(e:Exception){result.error("service",e.message,null)}
        }
    }
    private fun saveFile(src:File,path:String):String {
        require(path.split('/').all{it.isNotBlank() && it!=".." && it!="."})
        val name=path.substringAfterLast('/')
        val parent=path.substringBeforeLast('/',"")
        if(Build.VERSION.SDK_INT<29){
            val base=File(getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS),"Relay/$parent")
            base.mkdirs()
            var out=File(base,name)
            var n=1
            while(!out.createNewFile())out=File(base,"${n++}-$name")
            try { src.inputStream().use{input->out.outputStream().use{input.copyTo(it)}} } catch(e:Exception){out.delete();throw e}
            return out.path
        }
        val fields=ContentValues().apply{
            put(MediaStore.MediaColumns.DISPLAY_NAME,name)
            put(MediaStore.MediaColumns.RELATIVE_PATH,Environment.DIRECTORY_DOWNLOADS+"/Relay/"+parent)
            put(MediaStore.MediaColumns.IS_PENDING,1)
        }
        val uri=checkNotNull(contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI,fields))
        try{
            folders.write(src,uri)
            fields.clear();fields.put(MediaStore.MediaColumns.IS_PENDING,0)
            check(contentResolver.update(uri,fields,null,null) == 1)
            return listOf("Downloads/Relay",parent,folders.displayName(uri,name)).filter{it.isNotEmpty()}.joinToString("/")
        }catch(e:Exception){contentResolver.delete(uri,null,null);throw e}
    }
    override fun cleanUpFlutterEngine(engine: FlutterEngine) {
        TransferService.bridge=null
        stopService(Intent(this,TransferService::class.java))
        super.cleanUpFlutterEngine(engine)
    }
}
