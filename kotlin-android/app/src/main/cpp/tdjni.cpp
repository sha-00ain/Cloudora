// Thin JNI bridge to TDLib's JSON interface (libtdjson.so, built in CI).
// Requests and replies cross as UTF-8 byte arrays (JNI's own string encoding
// is "modified UTF-8" and would corrupt emoji).
#include <dlfcn.h>
#include <jni.h>

#include <cstring>
#include <mutex>

namespace {
using CreateFn = int (*)();
using SendFn = void (*)(int, const char*);
using ReceiveFn = const char* (*)(double);
using ExecuteFn = const char* (*)(const char*);

CreateFn td_create = nullptr;
SendFn td_send = nullptr;
ReceiveFn td_receive = nullptr;
ExecuteFn td_execute = nullptr;
std::once_flag once;

void load() {
  void* h = dlopen("libtdjson.so", RTLD_NOW);
  if (!h) return;
  td_create = reinterpret_cast<CreateFn>(dlsym(h, "td_create_client_id"));
  td_send = reinterpret_cast<SendFn>(dlsym(h, "td_send"));
  td_receive = reinterpret_cast<ReceiveFn>(dlsym(h, "td_receive"));
  td_execute = reinterpret_cast<ExecuteFn>(dlsym(h, "td_execute"));
}

bool ready() {
  std::call_once(once, load);
  return td_create && td_send && td_receive;
}

jbyteArray to_java(JNIEnv* env, const char* s) {
  if (!s) return nullptr;
  jsize n = static_cast<jsize>(std::strlen(s));
  jbyteArray out = env->NewByteArray(n);
  if (out) env->SetByteArrayRegion(out, 0, n, reinterpret_cast<const jbyte*>(s));
  return out;
}

// Copies a Java byte[] into a NUL-terminated buffer.
bool to_c(JNIEnv* env, jbyteArray in, char* buf, jsize cap) {
  jsize n = env->GetArrayLength(in);
  if (n >= cap) return false;
  env->GetByteArrayRegion(in, 0, n, reinterpret_cast<jbyte*>(buf));
  buf[n] = 0;
  return true;
}
}  // namespace

extern "C" {

JNIEXPORT jint JNICALL Java_com_cloudora_lite_TdNative_create(JNIEnv*, jclass) {
  return ready() ? td_create() : -1;
}

JNIEXPORT void JNICALL Java_com_cloudora_lite_TdNative_send(JNIEnv* env, jclass, jint id, jbyteArray req) {
  if (!ready()) return;
  jsize n = env->GetArrayLength(req);
  char* buf = new char[n + 1];
  if (to_c(env, req, buf, n + 1)) td_send(id, buf);
  delete[] buf;
}

JNIEXPORT jbyteArray JNICALL Java_com_cloudora_lite_TdNative_receive(JNIEnv* env, jclass, jdouble timeout) {
  if (!ready()) return nullptr;
  // The returned pointer is valid only until the next td_receive: copy now.
  return to_java(env, td_receive(timeout));
}

JNIEXPORT jbyteArray JNICALL Java_com_cloudora_lite_TdNative_execute(JNIEnv* env, jclass, jbyteArray req) {
  if (!ready() || !td_execute) return nullptr;
  jsize n = env->GetArrayLength(req);
  char* buf = new char[n + 1];
  jbyteArray out = nullptr;
  if (to_c(env, req, buf, n + 1)) out = to_java(env, td_execute(buf));
  delete[] buf;
  return out;
}

}  // extern "C"
