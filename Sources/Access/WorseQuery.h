//
//  WorseQuery.h
//
//  worse_query - A sandbox escape PoC for iOS 26 and 27, again.
//  Copyright (C) 2026 Taj C (forcequit)
//  Source: https://github.com/jailbreakdotparty/Erosion (GPL-3.0)
//  Licensed under the GNU General Public License, version 3 or later.
//

#ifndef WorseQuery_h
#define WorseQuery_h

#import <Foundation/Foundation.h>
#include <stdint.h>
#include <stdbool.h>

NS_ASSUME_NONNULL_BEGIN

/// Asks containermanagerd for a sandbox extension that covers `path`, using the
/// App Group named `group` as the anchor. Returns a handle to release with
/// `wq_release`, or a negative error code.
///
/// `alt_flags` selects the query flags shared App Group containers need on iOS 26.
/// `create_dir` skips the "target must exist" check.
int64_t wq_grant(NSString *path, NSString *group, bool alt_flags, bool create_dir);

/// Releases a handle returned by `wq_grant`.
void wq_release(int64_t handle);

NS_ASSUME_NONNULL_END

#endif /* WorseQuery_h */
