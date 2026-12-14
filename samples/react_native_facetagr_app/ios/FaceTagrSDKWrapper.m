#import "FaceTagrSDKWrapper.h"

@interface FaceTagrEngineBridge : NSObject

- (NSString *)initializeEngineWithLicense:(NSString *)encryptedLicense;
- (NSString *)initializeEngineWithLicense:(NSString *)encryptedLicense
                             refreshToken:(NSString * _Nullable)refreshToken;

- (NSString *)registerFaceFromImageData:(NSData *)imageData
                             externalId:(NSString *)externalId
                           externalName:(NSString *)externalName;
- (NSArray<NSDictionary *> *)detectFacesFromImageData:(NSData *)imageData;
- (NSString *)deleteRegisteredFace:(NSString *)externalId;
- (NSString *)updateEnrollmentLimit:(NSString *)signedUpdate;
- (NSString *)updateSettings:(NSDictionary *)settings;
- (NSString *)restoreFaceTemplate:(NSString *)encryptedTemplate;
- (NSString *)registerFaceAndExportTemplateFromImageData:(NSData *)imageData externalId:(NSString *)externalId externalName:(NSString *)externalName;
- (NSString *)saveModelFilesFromDirectory:(NSString *)sourceDirectoryPath;
- (NSString * _Nullable)devicePublicKey;
- (NSString *)saveModelFilesFromDirectory:(NSString *)sourceDirectoryPath
                                fileToken:(NSString * _Nullable)fileToken;
- (NSString *)saveDataToken:(NSString * _Nullable)dataToken;
- (void)shutdownEngine;

@end

@interface FaceTagrSDKWrapper ()

@property(nonatomic, strong) FaceTagrEngineBridge *engine;

@end

@implementation FaceTagrSDKWrapper

- (NSString *)initializeEngineWithLicense:(NSString *)licenseToken {
  return [self.engine initializeEngineWithLicense:licenseToken];
}

- (NSString *)initializeEngineWithLicense:(NSString *)licenseToken
                             refreshToken:(NSString *)refreshToken {
  return [self.engine initializeEngineWithLicense:licenseToken refreshToken:refreshToken];
}

- (instancetype)init {
  self = [super init];
  if (self) {
    _engine = [[FaceTagrEngineBridge alloc] init];
  }
  return self;
}

- (NSString *)registerFaceFromImageData:(NSData *)imageData
                             externalId:(NSString *)externalId
                           externalName:(NSString *)externalName {
  return [self.engine registerFaceFromImageData:imageData
                                     externalId:externalId
                                   externalName:externalName];
}

- (NSArray<NSDictionary *> *)detectFacesFromImageData:(NSData *)imageData {
  return [self.engine detectFacesFromImageData:imageData];
}

- (NSString *)deleteRegisteredFace:(NSString *)externalId {
  return [self.engine deleteRegisteredFace:externalId];
}

- (NSString *)updateEnrollmentLimit:(NSString *)signedUpdate {
  return [self.engine updateEnrollmentLimit:signedUpdate];
}

- (NSString *)updateSettings:(NSDictionary *)settings { return [self.engine updateSettings:settings]; }
- (NSString *)restoreFaceTemplate:(NSString *)encryptedTemplate { return [self.engine restoreFaceTemplate:encryptedTemplate]; }
- (NSString *)registerFaceAndExportTemplateFromImageData:(NSData *)imageData externalId:(NSString *)externalId externalName:(NSString *)externalName {
  return [self.engine registerFaceAndExportTemplateFromImageData:imageData externalId:externalId externalName:externalName];
}
- (NSString *)saveModelFilesFromDirectory:(NSString *)sourceDirectoryPath { return [self.engine saveModelFilesFromDirectory:sourceDirectoryPath]; }
- (NSString *)devicePublicKey { return [self.engine devicePublicKey]; }
- (NSString *)saveModelFilesFromDirectory:(NSString *)sourceDirectoryPath fileToken:(NSString *)fileToken {
  return [self.engine saveModelFilesFromDirectory:sourceDirectoryPath fileToken:fileToken];
}
- (NSString *)saveDataToken:(NSString *)dataToken { return [self.engine saveDataToken:dataToken]; }

- (void)shutdownEngine {
  [self.engine shutdownEngine];
}

@end
