package com.molvess.para_defteri_flutter

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class CloudJob : JobService() {
    companion object {
        private const val ID = 4128
        private const val CHANNEL = "com.molvess.ledger/cloud"
        private var foreground: MethodChannel? = null
        private var worker: CloudJob? = null
        private val waiting = mutableListOf<MethodChannel.Result>()

        private fun configure(context: Context, enabled: Boolean) {
            val scheduler = context.getSystemService(JobScheduler::class.java)
            if (!enabled) {
                scheduler.cancel(ID)
            } else if (scheduler.getPendingJob(ID) == null) {
                val job = JobInfo.Builder(ID, ComponentName(context, CloudJob::class.java))
                    .setPersisted(true)
                    .setPeriodic(TimeUnit.MINUTES.toMillis(30))
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .build()
                check(scheduler.schedule(job) == JobScheduler.RESULT_SUCCESS)
            }
        }

        fun attach(context: Context, engine: FlutterEngine): MethodChannel {
            val channel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            foreground = channel
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "ready" -> {
                        val running = worker
                        if (running == null) {
                            result.success(null)
                        } else {
                            waiting.add(result)
                            // Give a finishing job a short grace period. Foreground
                            // startup must not wait for a stalled network request.
                            running.active?.let { job ->
                                running.main.postDelayed({ running.finish(job, false) }, 3000)
                            }
                        }
                    }
                    "schedule" -> try {
                        configure(context, call.arguments == true)
                        result.success(null)
                    } catch (_: RuntimeException) {
                        result.error("SCHEDULE", "Android görevi oluşturulamadı.", null)
                    }
                    else -> result.notImplemented()
                }
            }
            return channel
        }

        fun detach(channel: MethodChannel) {
            if (foreground === channel) foreground = null
            channel.setMethodCallHandler(null)
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor()
    private var engine: FlutterEngine? = null
    private var active: JobParameters? = null

    override fun onStartJob(params: JobParameters): Boolean {
        if (worker != null) return false
        active = params
        main.postDelayed({ finish(params, true) }, 90000)
        val channel = foreground
        if (channel != null) {
            channel.invokeMethod("sync", null, object : MethodChannel.Result {
                override fun success(result: Any?) = finish(params, false)
                override fun error(code: String, message: String?, details: Any?) = finish(params, true)
                override fun notImplemented() = finish(params, false)
            })
            return true
        }
        worker = this
        try {
            val headless = FlutterEngine(applicationContext)
            engine = headless
            val messenger = headless.dartExecutor.binaryMessenger
            MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
                if (call.method == "done") {
                    result.success(null)
                    main.post { finish(params, call.arguments != true) }
                } else result.notImplemented()
            }
            MethodChannel(messenger, "com.molvess.ledger/files").setMethodCallHandler { call, result ->
                if (call.method != "syncReminders") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val items = call.argument<String>("items") ?: "[]"
                io.execute {
                    val state = runCatching { ReminderScheduler.sync(applicationContext, JSONArray(items)) }
                    main.post {
                        if (active === params) state.fold({ result.success(it) },
                            { result.error("REMINDER", "Hatırlatıcılar güncellenemedi.", null) })
                    }
                }
            }
            val path = FlutterInjector.instance().flutterLoader().findAppBundlePath()
            headless.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(path, "backgroundSync"))
        } catch (_: RuntimeException) {
            release()
            return false
        }
        return true
    }

    private fun finish(params: JobParameters, retry: Boolean) {
        if (active !== params) return
        release()
        jobFinished(params, retry)
    }

    private fun release() {
        active = null
        main.removeCallbacksAndMessages(null)
        engine?.destroy()
        engine = null
        if (worker === this) {
            worker = null
            waiting.forEach { it.success(null) }
            waiting.clear()
        }
    }

    override fun onStopJob(params: JobParameters): Boolean {
        release()
        return true
    }

    override fun onDestroy() {
        release()
        io.shutdown()
        super.onDestroy()
    }
}
