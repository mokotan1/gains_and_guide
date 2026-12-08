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
                걸음 수와 소모 열량은 선택한 날짜의 식단에서 기록한 섭취량과 함께 보여줍니다. 운동 시간과 거리는 운동과 걷기의 열량을 계산하는 데 사용합니다. 이 계산은 휴대폰에서 이루어집니다.

                운동 기록 가져오기를 선택하면 운동 유형, 거리와 심박 기록을 읽어 유산소 기록에 표시합니다. 연결을 관리하려면 휴대폰의 헬스 커넥트에서 앱 권한을 열어 주세요.
                """.trimIndent(),
            )
            .setPositiveButton("닫기") { _, _ -> finish() }
            .setOnCancelListener { finish() }
            .show()
    }
}
