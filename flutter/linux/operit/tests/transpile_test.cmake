function(transpile request expected_status)
  set(input "${CMAKE_CURRENT_BINARY_DIR}/transpile-request.jsonl")
  file(WRITE "${input}" "${request}\n")
  execute_process(COMMAND "${WORKER}" --transpile-ts
    INPUT_FILE "${input}" OUTPUT_VARIABLE output RESULT_VARIABLE status TIMEOUT 5)
  file(REMOVE "${input}")
  if(NOT status STREQUAL "${expected_status}")
    message(FATAL_ERROR "Compiler worker exited with ${status}. Expected ${expected_status}.")
  endif()
  if(expected_status EQUAL 0 AND NOT output MATCHES "^V\\{")
    message(FATAL_ERROR "Compiler worker did not send a result frame.")
  endif()
  foreach(field IN LISTS ARGN)
    string(FIND "${output}" "${field}" position)
    if(position EQUAL -1)
      message(FATAL_ERROR "Compiler result is missing ${field}. Result was ${output}.")
    endif()
  endforeach()
endfunction()

transpile([=[{"fileName":"src/tool.ts","source":"import './helper.js';\nthrow new Error('compile only');\nexport const value: number = 42;"}]=] 0
  [=["version":"5.9.3"]=] [=["fileName":"src/tool.ts"]=] [=["diagnostics":[]]=]
  [=["specifier":"./helper.js"]=] [=[throw new Error('compile only')]=] [=[exports.value = 42]=])
transpile([=[{"fileName":"invalid.ts","source":"// Invalid annotation\nconst broken: = 1;"}]=] 0
  [=["output":null]=] [=["code":1110]=] [=["line":2]=] [=["column":15]=])
transpile([=[{"fileName":"tool.js","source":"require('./helper.js');","inspectOnly":true}]=] 0
  [=["specifier":"./helper.js"]=] [=["diagnostics":[]]=])
transpile([=[{"fileName":"tool.ts","source":"","inspectOnly":"true"}]=] 2)
transpile([=[{"fileName":"tool.ts",
"source":""}]=] 2)

set(utf8_source "界")
foreach(power RANGE 1 15)
  string(APPEND utf8_source "${utf8_source}")
endforeach()
transpile("{\"fileName\":\"tool.ts\",\"source\":\"//${utf8_source}\"}" 2)
