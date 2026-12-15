package com.example.gains_and_guide

import android.app.Activity
import android.app.AlertDialog
import android.os.Bundle

class HealthPermissionsActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        AlertDialog.Builder(this)
            .setTitle("헬스 커넥트 권한")
            .setMessage(
                """
                걸음 수와 소모 열량은 리포트의 소모 열량 화면에서 식단에 기록한 섭취량과 함께 보여줍니다. 운동 시간과 거리는 운동과 걷기의 열량을 계산하는 데 사용합니다. 이 계산은 휴대폰에서 이루어집니다.

                오늘 걸음 수와 센서 기준값을 이 휴대폰에 저장해 앱을 업데이트해도 이어서 집계합니다. 날짜가 바뀌면 새로 집계합니다.

                삼성 헬스가 공유한 걸음 수를 앱과 알림창에 우선 표시합니다. 공유 기록이 없으면 헬스 커넥트 전체 집계와 휴대폰 센서를 사용합니다. 걸음 알림은 리포트의 하루 걸음 카드나 알림에서 끌 수 있습니다.

                운동 기록 가져오기를 선택하면 운동 유형, 거리와 심박 기록을 읽어 유산소 기록에 표시합니다. 연결을 관리하려면 휴대폰의 헬스 커넥트에서 앱 권한을 열어 주세요.
                """.trimIndent(),
            )
            .setPositiveButton("닫기") { _, _ -> finish() }
            .setOnCancelListener { finish() }
            .show()
    }
}
