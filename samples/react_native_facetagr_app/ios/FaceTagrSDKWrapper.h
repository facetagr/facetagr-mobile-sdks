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
/// Send as `DevicePublicKey` at device registration.
- (NSString * _Nullable)devicePublicKey;
/// `file_token` of the same registration response as the models.
- (NSString *)saveModelFilesFromDirectory:(NSString *)sourceDirectoryPath
                                fileToken:(NSString * _Nullable)fileToken;
/// `data_token` of the registration response; needed for face template export and restore.
- (NSString *)saveDataToken:(NSString * _Nullable)dataToken;
- (void)shutdownEngine;

@end

NS_ASSUME_NONNULL_END
