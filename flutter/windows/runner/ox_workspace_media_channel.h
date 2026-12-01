#ifndef OX_WORKSPACE_MEDIA_CHANNEL_H_
#define OX_WORKSPACE_MEDIA_CHANNEL_H_

#include <flutter/binary_messenger.h>
#include <flutter_texture_registrar.h>

#include <memory>

namespace ox {

class WorkspaceMediaChannel {
public:
  WorkspaceMediaChannel(flutter::BinaryMessenger *messenger,
                        FlutterDesktopTextureRegistrarRef textures);
  ~WorkspaceMediaChannel();

private:
  class State;
  std::unique_ptr<State> state_;
};

} // namespace ox

#endif // OX_WORKSPACE_MEDIA_CHANNEL_H_
