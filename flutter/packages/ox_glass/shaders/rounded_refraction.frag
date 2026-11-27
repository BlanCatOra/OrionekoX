#include <flutter/runtime_effect.glsl>

uniform vec2 u_textureSize;
uniform vec4 u_bounds;
uniform float u_radius;
uniform float u_band;
uniform vec2 u_view;
uniform float u_blurMargin;
uniform sampler2D u_backdrop;
out vec4 fragColor;

void main() {
  vec2 pixel = FlutterFragCoord().xy;
  fragColor = vec4(0.0);
  vec2 halfSize = u_bounds.zw * 0.5;
  vec2 point = pixel - u_bounds.xy - halfSize;
  vec2 edge = abs(point) - halfSize;
  // 裁切或缩放后的中间纹理使用自身的坐标系，此时沿用高斯模糊。
  vec2 expansion = u_textureSize - u_view;
  bool viewOrigin = min(expansion.x, expansion.y) >= -2.0 &&
                    max(expansion.x, expansion.y) <= u_blurMargin;
  if (viewOrigin && max(edge.x, edge.y) <= 1.0) {
    float radius = min(u_radius, min(halfSize.x, halfSize.y));
    vec2 q = edge + radius;
    vec2 corner = max(q, vec2(0.0));
    float arc = length(corner);
    float depth = radius - arc - min(max(q.x, q.y), 0.0);
    float band = min(u_band, radius);
    if (band > 0.0 && depth >= -1.0 && depth < band) {
      vec2 normal = arc > 0.0001
          ? sign(point) * corner / arc
          : (q.x > q.y ? vec2(sign(point.x), 0.0) : vec2(0.0, sign(point.y)));
      float slope = 1.0 - smoothstep(0.0, band, max(depth, 0.0));
      vec2 uv = (pixel - normal * (0.5 * band * slope)) / u_textureSize;
#if defined(IMPELLER_TARGET_OPENGLES) && !defined(IMPELLER_OPENGLES_UNFLIPPED_DEPRECATED)
      uv.y = 1.0 - uv.y;
#endif
      fragColor = texture(u_backdrop, uv);
    }
  }
}
