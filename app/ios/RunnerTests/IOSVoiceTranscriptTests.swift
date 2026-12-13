import Foundation
import XCTest
@testable import Runner

/// The phone's recognizer revises what it has already put down: the same words
/// come back worded differently. The transcript must end up with one of them,
/// not both.
final class IOSVoiceTranscriptTests: XCTestCase {
  private let start = Date(timeIntervalSince1970: 1_700_000_000)

  private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

  func testARewordedSentenceReplacesTheEarlierWording() {
    var transcript = Transcript()
    let first = "查看磁盘的消息泄露状态及进程的排行写入不需要。"
    let again = "查看磁盘的相信写入状态及进程的排行写入不需要。"
    _ = transcript.heard(first, ends: false, at: at(0))
    XCTAssertEqual(transcript.heard(again, ends: true, at: at(1.5)), again)
  }

  func testARewordedSecondSentenceDoesNotRepeatTheFirst() {
    var transcript = Transcript()
    let one = "查看磁盘的消息泄露状态及进程的排行写入不需要。"
    let oneAgain = "查看磁盘的相信写入状态及进程的排行写入不需要。"
    let two = "坐到那个存储的单独页面里面直接坐到芥蓝里面，然后存储那也好编辑在左边弹出就可以了。"
    let twoAgain = "坐到那个存储的单独页面里面直接坐到概览里面，然后存储那也好点击，在左边弹出就可以了。"
    _ = transcript.heard(one, ends: false, at: at(0))
    _ = transcript.heard(oneAgain, ends: true, at: at(1.5))
    _ = transcript.heard(two, ends: false, at: at(4))
    XCTAssertEqual(transcript.heard(twoAgain, ends: true, at: at(5.5)), oneAgain + twoAgain)
  }

  func testWordsSaidAfterAPauseAreKept() {
    var transcript = Transcript()
    _ = transcript.heard("明天下午三点", ends: true, at: at(0))
    XCTAssertEqual(transcript.heard("提醒我开会", ends: true, at: at(3)), "明天下午三点提醒我开会")
  }

  func testShortSayingsThatDifferAreBothKept() {
    var transcript = Transcript()
    _ = transcript.heard("打开设置", ends: true, at: at(0))
    XCTAssertEqual(transcript.heard("关闭网络", ends: true, at: at(3)), "打开设置关闭网络")
  }

  func testTheSameWordsGrowingReplaceTheEarlierOnes() {
    var transcript = Transcript()
    _ = transcript.heard("打开设置", ends: true, at: at(0))
    _ = transcript.heard("打开设置然后打开网络", ends: true, at: at(3))
    XCTAssertEqual(
      transcript.heard("打开设置然后打开网络还有蓝牙", ends: false, at: at(4)),
      "打开设置然后打开网络还有蓝牙")
  }
}
