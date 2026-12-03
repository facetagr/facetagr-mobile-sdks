#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface FaceTagrSDKWrapper : NSObject

- (NSString *)initializeEngineWithLicense:(NSString *)licenseToken;
- (NSString *)initializeEngineWithLicense:(NSString *)licenseToken
                             refreshToken:(NSString * _Nullable)refreshToken;

- (NSString *)registerFaceFromImageData:(NSData *)imageData
                             externalId:(NSString *)externalId
                           externalName:(NSString *)externalName;
- (NSArray<NSDictionary *> *)detectFacesFromImageData:(NSData *)imageData;
- (NSString *)deleteRegisteredFace:(NSString *)externalId;
- (NSString *)updateEnrollmentLimit:(NSString *)signedUpdate;
- (NSString *)updateSettings:(NSDictionary *)settings;
- (NSString *)restoreFaceTemplate:(NSString *)encryptedTemplate;
- (NSString *)registerFaceAndExportTemplateFromImageData:(NSData *)imageData
                                              externalId:(NSString *)externalId
                                            externalName:(NSString *)externalName;
- (NSString *)saveModelFilesFromDirectory:(NSString *)sourceDirectoryPath;
- (void)shutdownEngine;

@end

NS_ASSUME_NONNULL_END
