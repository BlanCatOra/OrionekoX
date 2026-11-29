#include <flutter/runtime_effect.glsl>

uniform vec2 u_textureSize;
uniform vec4 u_bounds;
uniform vec4 u_radii;
uniform float u_band;
uniform float u_strength;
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
    vec2 local = point + halfSize;
    vec2 size = u_bounds.zw;
    vec2 center = local;
    float radius = 0.0;
    if (local.x < u_radii.x && local.y < u_radii.x) {
      radius = u_radii.x;
      center = vec2(radius);
    } else if (local.x > size.x - u_radii.y && local.y < u_radii.y) {
      radius = u_radii.y;
      center = vec2(size.x - radius, radius);
    } else if (local.x > size.x - u_radii.z && local.y > size.y - u_radii.z) {
      radius = u_radii.z;
      center = size - vec2(radius);
    } else if (local.x < u_radii.w && local.y > size.y - u_radii.w) {
      radius = u_radii.w;
      center = vec2(radius, size.y - radius);
    }
    vec2 corner = local - center;
    float arc = length(corner);
    float depth = arc > 0.0001 ? radius - arc : -max(edge.x, edge.y);
    float band = min(u_band, min(halfSize.x, halfSize.y));
    if (band > 0.0 && depth >= -1.0 && depth < band) {
      vec2 normal = arc > 0.0001
          ? corner / arc
          : (edge.x > edge.y ? vec2(sign(point.x), 0.0) : vec2(0.0, sign(point.y)));
      float slope = 1.0 - smoothstep(0.0, band, max(depth, 0.0));
      vec2 uv = (pixel - normal * (0.5 * band * slope * u_strength)) / u_textureSize;
#if defined(IMPELLER_TARGET_OPENGLES) && !defined(IMPELLER_OPENGLES_UNFLIPPED_DEPRECATED)
      uv.y = 1.0 - uv.y;
#endif
      fragColor = texture(u_backdrop, uv);
    }
  }
}
