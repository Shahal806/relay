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
    private var asked = false
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger,"relay/background")
        TransferService.bridge = channel
        channel.setMethodCallHandler { call, result ->
            try {
                val service = Intent(this,TransferService::class.java)
                when(call.method) {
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
                                val out=saveFile(src,path)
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
            src.inputStream().use{input->out.outputStream().use{input.copyTo(it)}}
            return out.path
        }
        val fields=ContentValues().apply{
            put(MediaStore.MediaColumns.DISPLAY_NAME,name)
            put(MediaStore.MediaColumns.RELATIVE_PATH,Environment.DIRECTORY_DOWNLOADS+"/Relay/"+parent)
            put(MediaStore.MediaColumns.IS_PENDING,1)
        }
        val uri=checkNotNull(contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI,fields))
        try{
            checkNotNull(contentResolver.openOutputStream(uri)).use{out->src.inputStream().use{it.copyTo(out)}}
            fields.clear();fields.put(MediaStore.MediaColumns.IS_PENDING,0)
            contentResolver.update(uri,fields,null,null)
            return "Downloads/Relay/$path"
        }catch(e:Exception){contentResolver.delete(uri,null,null);throw e}
    }
    override fun cleanUpFlutterEngine(engine: FlutterEngine) {
        TransferService.bridge=null
        stopService(Intent(this,TransferService::class.java))
        super.cleanUpFlutterEngine(engine)
    }
}
