package app.meridian.authenticator.neon

import android.content.pm.ApplicationInfo
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

// FlutterFragmentActivity: the biometric prompt (local_auth) is a fragment.
class MainActivity : FlutterFragmentActivity() {
    private val worker = Executors.newSingleThreadExecutor()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Release builds keep codes out of screenshots, screen recordings and the
        // recent-apps preview. Debug builds stay capturable for development.
        val debuggable = applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0
        if (!debuggable) {
            window.setFlags(WindowManager.LayoutParams.FLAG_SECURE, WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "authenticator/crypto")
            .setMethodCallHandler { call, result ->
                if (call.method != "pbkdf2") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val password = call.argument<ByteArray>("password")
                val salt = call.argument<ByteArray>("salt")
                val iterations = call.argument<Int>("iterations")
                val length = call.argument<Int>("length")
                if (password == null || salt == null || iterations == null || length == null) {
                    result.error("args", "missing argument", null)
                    return@setMethodCallHandler
                }
                // 600 000 rounds take a moment: keep them off the main thread.
                worker.execute {
                    try {
                        val key = Pbkdf2.derive(password, salt, iterations, length)
                        runOnUiThread { result.success(key) }
                    } catch (error: Exception) {
                        runOnUiThread { result.error("pbkdf2", error.message, null) }
                    } finally {
                        password.fill(0)
                    }
                }
            }
    }

    override fun onDestroy() {
        worker.shutdown()
        super.onDestroy()
    }
}
