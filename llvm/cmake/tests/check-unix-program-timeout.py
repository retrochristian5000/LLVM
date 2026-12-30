#!/usr/bin/env python3
"""Compile the actual Unix WaitForProgram body and exercise real child waits.

Only LLVM value/error plumbing is stubbed. Process creation, wait4, signals,
sleeping and clocks use the native host. Full SupportTests cover the public API.
"""
import os
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
source = (root / "lib/Support/Unix/Program.inc").read_text()
start = source.index("static ProcessInfo WaitForProgram(")
end = source.index("\nstd::error_code llvm::sys::ChangeStdinMode", start)
body = source[start:end]
preamble = r"""
#include <algorithm>
#include <cassert>
#include <cerrno>
#include <chrono>
#include <cstring>
#include <iostream>
#include <optional>
#include <pthread.h>
#include <signal.h>
#include <string>
#include <sys/resource.h>
#include <sys/wait.h>
#include <thread>
#include <unistd.h>
#include <cstdint>
struct ProcessInfo { pid_t Pid = 0; int ReturnCode = 0; };
struct ProcessStatistics {
  std::chrono::microseconds TotalTime, UserTime;
  uint64_t PeakMemory;
};
namespace llvm { namespace sys {
using ::wait4;
static std::string StrError(int E) { return strerror(E); }
}}
namespace sys = llvm::sys;
static std::chrono::microseconds toDuration(timeval T) {
  return std::chrono::seconds(T.tv_sec) + std::chrono::microseconds(T.tv_usec);
}
static bool MakeErrMsg(std::string *E, std::string Message, int N = errno) {
  if (E) *E = N ? Message + ": " + strerror(N) : Message;
  return true;
}
// Compatibility plumbing for the original implementation, allowing the
// same regression to reproduce the failure before the change.
static void TimeOutHandler(int) {}
template <class F> struct ScopeExit { F Fn; ~ScopeExit() { Fn(); } };
template <class F> ScopeExit<F> scope_exit(F Fn) { return {Fn}; }
"""
tests = r"""
using namespace std::chrono_literals;
static void Handler(int) {}
static ProcessInfo child(unsigned Millis, int ExitCode, int Sig = 0) {
  pid_t P = fork();
  assert(P >= 0);
  if (P == 0) {
    std::this_thread::sleep_for(std::chrono::milliseconds(Millis));
    if (Sig) raise(Sig);
    _exit(ExitCode);
  }
  return {P, 0};
}
static bool check(bool B, const char *What) {
  if (!B) std::cerr << "FAIL: " << What << '\n';
  return B;
}
int main(int argc, char **argv) {
  assert(argc == 2);
  const std::string Case = argv[1];
  std::string Error;
  std::optional<ProcessStatistics> Stats;
  int Signal = 0;
  if (Case == "interrupt") {
    struct sigaction Action{}, Old{};
    Action.sa_handler = Handler;
    sigemptyset(&Action.sa_mask);
    assert(sigaction(SIGUSR1, &Action, &Old) == 0);
    auto P = child(400, 7);
    auto Main = pthread_self();
    std::thread Interrupt([&] {
      for (int I = 0; I < 3; ++I) {
        std::this_thread::sleep_for(40ms);
        assert(pthread_kill(Main, SIGUSR1) == 0);
      }
    });
    auto R = WaitForProgram(P, 2, &Error, &Stats, false, Signal);
    Interrupt.join();
    sigaction(SIGUSR1, &Old, nullptr);
    std::cout << "interrupt return=" << R.ReturnCode << " signal=" << Signal
              << " error=" << Error << '\n';
    return !check(R.Pid == P.Pid && R.ReturnCode == 7 && Signal == 0 &&
                  Error.empty() && Stats.has_value(), "harmless EINTR must not kill");
  }
  if (Case == "timeout") {
    auto P = child(10000, 0);
    auto Start = std::chrono::steady_clock::now();
    auto R = WaitForProgram(P, 1, &Error, &Stats, false, Signal);
    auto Elapsed = std::chrono::steady_clock::now() - Start;
    int Status;
    errno = 0;
    return !check(R.ReturnCode == -2 && Signal == 0 &&
                  Error.find("timed out") != std::string::npos &&
                  Elapsed >= 900ms && Elapsed < 3s &&
                  waitpid(P.Pid, &Status, WNOHANG) == -1 && errno == ECHILD,
                  "true timeout must reap only the intended child");
  }
  if (Case == "poll") {
    auto P = child(1400, 17);
    auto N = WaitForProgram(P, 0, &Error, &Stats, false, Signal);
    auto T = WaitForProgram(P, 1, &Error, &Stats, true, Signal);
    auto R = WaitForProgram(P, std::nullopt, &Error, &Stats, false, Signal);
    return !check(N.Pid == 0 && T.Pid == 0 && R.Pid == P.Pid &&
                  R.ReturnCode == 17 && Signal == 0 && Error.empty(),
                  "polling must never terminate a live child");
  }
  if (Case == "signal") {
    auto P = child(20, 0, SIGKILL);
    auto R = WaitForProgram(P, 2, &Error, &Stats, false, Signal);
    return !check(R.Pid == P.Pid && R.ReturnCode == -2 && Signal == SIGKILL &&
                  Error.find("timed out") == std::string::npos,
                  "actual SIGKILL must not be relabeled timeout");
  }
  if (Case == "alarm") {
    struct sigaction Action{}, Before{}, After{};
    Action.sa_handler = Handler;
    sigemptyset(&Action.sa_mask);
    assert(sigaction(SIGALRM, &Action, &Before) == 0);
    alarm(10);
    auto P = child(20, 0);
    auto R = WaitForProgram(P, 1, &Error, &Stats, false, Signal);
    unsigned Remaining = alarm(0);
    sigaction(SIGALRM, nullptr, &After);
    sigaction(SIGALRM, &Before, nullptr);
    return !check(R.ReturnCode == 0 && Remaining >= 8 &&
                  After.sa_handler == Handler, "caller alarm must survive");
  }
  if (Case == "concurrent") {
    auto P = child(10000, 0);
    auto Q = child(1400, 9);
    ProcessInfo A, B;
    int OtherSignal = 0;
    std::string OtherError;
    auto Start = std::chrono::steady_clock::now();
    std::thread First([&] {
      A = WaitForProgram(P, 1, &Error, nullptr, false, Signal);
    });
    B = WaitForProgram(Q, 3, &OtherError, nullptr, false, OtherSignal);
    First.join();
    return !check(A.ReturnCode == -2 && Signal == 0 &&
                  Error.find("timed out") != std::string::npos &&
                  B.Pid == Q.Pid && B.ReturnCode == 9 &&
                  OtherSignal == 0 && OtherError.empty() &&
                  std::chrono::steady_clock::now() - Start < 4s,
                  "individual deadlines must not interfere");
  }
  if (Case == "other-child") {
    auto Other = child(0, 37);
    auto P = child(10000, 0);
    auto R = WaitForProgram(P, 1, &Error, nullptr, false, Signal);
    int Status = 0;
    return !check(R.ReturnCode == -2 && waitpid(Other.Pid, &Status, 0) ==
                  Other.Pid && WIFEXITED(Status) && WEXITSTATUS(Status) == 37,
                  "another child must not be reaped");
  }
  return 1;
}
"""
with tempfile.TemporaryDirectory(prefix="llvm-process-timeout-") as tmp:
    tmp = Path(tmp)
    cpp = tmp / "wait.cpp"
    exe = tmp / "wait"
    cpp.write_text(preamble + body + tests)
    subprocess.run([os.environ.get("CXX", "c++"), "-std=c++17", "-pthread",
                    str(cpp), "-o", str(exe)], check=True)
    for case in ("interrupt", "timeout", "poll", "signal", "alarm",
                 "concurrent", "other-child"):
        subprocess.run([str(exe), case], check=True, timeout=7)
        print(case, "passed", flush=True)
