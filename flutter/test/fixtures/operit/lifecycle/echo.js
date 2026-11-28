/* METADATA
{
  "name": "echo",
  "display_name": "回显文字",
  "tools": [
    {
      "name": "echo",
      "description": "原样返回 text，供验证工具调用。传入 block-demo 可触发示例包的拦截。",
      "parameters": [{"name": "text", "type": "string", "required": true}]
    }
  ]
}
*/
exports.echo = ({text}) => ({echo: text});
